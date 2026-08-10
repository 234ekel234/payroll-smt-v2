# app/services/daily_time_record_importer.rb
class DailyTimeRecordImporter
  require "roo"
  require "google/apis/sheets_v4"
  require "googleauth"

  SCOPE = Google::Apis::SheetsV4::AUTH_SPREADSHEETS_READONLY

  def initialize(file: nil, google_sheet_id: nil, sheet_range: "Sheet1!A2:F")
    @file = file
    @google_sheet_id = google_sheet_id&.include?("docs.google.com") ? extract_spreadsheet_id(google_sheet_id) : google_sheet_id
    @sheet_range = sheet_range
  end

  # ------------------------
  # Entry Point
  # ------------------------
  def import
    if @google_sheet_id
      import_from_google
    elsif @file
      import_from_file
    else
      raise ArgumentError, "No source provided for import"
    end
  end

  private

  # ------------------------
  # Google Sheets import
  # ------------------------
  def import_from_google
    service = Google::Apis::SheetsV4::SheetsService.new
    service.authorization = Google::Auth::ServiceAccountCredentials.make_creds(
      json_key_io: File.open(Rails.root.join("config/google_service_account.json")),
      scope: SCOPE
    )

    response = service.get_spreadsheet_values(@google_sheet_id, @sheet_range)
    return unless response.values

    response.values.each_with_index do |row, index|
      import_row(row, index + 2) # +2 because of header
    end
  end

  # ------------------------
  # Local file import (CSV/XLSX)
  # ------------------------
  def import_from_file
    spreadsheet = Roo::Spreadsheet.open(@file.path)
    sheet = spreadsheet.sheet(0)

    sheet.each_row_streaming(offset: 1) do |row|
      values = row.map(&:cell_value)
      import_row(values)
    end
  end

  # ------------------------
  # Process single row
  # ------------------------
  def import_row(row, row_number = nil)
    person_id, fname, lname, date_val, clock_in_val, clock_out_val = row

    employee = Employee.find_by(person_id: person_id)
    unless employee
      log_warn("Row #{row_number}: Employee #{person_id} not found, skipping") if row_number
      return
    end

    # CRITICAL: MM/DD/YYYY Parsing logic
    date = parse_date(date_val)
    unless date
      log_warn("Row #{row_number}: Invalid date format '#{date_val}'. Expected MM/DD/YYYY.") if row_number
      return
    end

    clock_in  = parse_time_for_date(clock_in_val, date)
    clock_out = parse_time_for_date(clock_out_val, date)
    unless clock_in && clock_out
      log_warn("Row #{row_number}: Invalid clock in/out time for #{person_id}, skipping") if row_number
      return
    end

    # FIX: Handle overnight shifts (e.g., 10 PM to 6 AM). Strictly less-than —
    # an equal clock-out is a zero-length punch, not a 24-hour shift.
    clock_out += 1.day if clock_out < clock_in

    record = DailyTimeRecord.find_or_initialize_by(employee: employee, date: date)
    record.clock_in  = clock_in
    record.clock_out = clock_out

    saved = begin
      record.save
    rescue ActiveRecord::RecordNotUnique
      # Another writer inserted this employee/date between the lookup above and
      # the save. The unique index rejects that rather than letting a duplicate
      # through (a duplicate would pay the day twice), so adopt the row that won
      # and apply this file's times to it — the same outcome as re-importing.
      existing = DailyTimeRecord.find_by(employee: employee, date: date)
      record = existing if existing
      existing ? existing.update(clock_in: clock_in, clock_out: clock_out) : false
    end

    if saved
      log_info("Row #{row_number || ''}: Imported #{person_id} on #{date.strftime('%m/%d/%Y')}")
    else
      log_warn("Row #{row_number || ''}: Failed to save record: #{record.errors.full_messages.join(', ')}")
    end
  end

  # ------------------------
  # Helpers
  # ------------------------

  def parse_date(value)
    return nil if value.blank?
    # If the importer already converted it to a Date/DateTime object (common in Roo/XLSX)
    return value.to_date if value.is_a?(Date) || value.is_a?(Time) || value.is_a?(DateTime)

    begin
      # Try explicit MM/DD/YYYY first
      Date.strptime(value.to_s.strip, "%m/%d/%Y")
    rescue ArgumentError
      # Fallback to general parsing (handles YYYY-MM-DD or other formats)
      Date.parse(value.to_s) rescue nil
    end
  end

  def parse_time_for_date(value, date)
    return nil if value.blank?

    begin
      # Use Time.zone to respect Asia/Manila
      t = value.is_a?(Time) || value.is_a?(DateTime) ? value : Time.zone.parse(value.to_s)
      return nil unless t

      # Re-build time on the specific date to avoid "Year 2000" or timezone drift
      Time.zone.local(date.year, date.month, date.day, t.hour, t.min, t.sec)
    rescue ArgumentError
      nil
    end
  end

  def extract_spreadsheet_id(url)
    match = url.match(%r{/d/([a-zA-Z0-9_-]+)})
    raise ArgumentError, "Invalid Google Sheet URL" unless match
    match[1]
  end

  def log_warn(message)
    Rails.logger.warn(message)
  end

  def log_info(message)
    Rails.logger.info(message)
  end
end
