class DailyTimeRecordsController < ApplicationController
  before_action :require_staff,
                only: %i[new create edit update destroy import_file import_google
                         override remove_override]
  before_action :set_daily_time_record,
                only: %i[show edit update destroy override remove_override]

  def index
    # 1. Base query with eager loading to prevent N+1 queries
    @companies = Employee.distinct.pluck(:company).compact.sort
    @daily_time_records = DailyTimeRecord.includes(:employee, :time_slices).order(date: :desc)

    # 2. Filter by Employee Name
    if params[:employee_name].present?
      @daily_time_records = @daily_time_records.joins(:employee)
                                             .where("employees.name ILIKE ?", "%#{params[:employee_name]}%")
    end

    # 3. Filter by Company
    if params[:company].present?
      @daily_time_records = @daily_time_records.joins(:employee)
                                             .where(employees: { company: params[:company] })
    end

    # 4. Filter by Status.
    # abnormal_situation is a comma-joined LIST ("Late, OT"), so these match on
    # content rather than equality. The old filters compared against "Absence",
    # a string build_abnormal_string never writes ("Absent"), so both the Absence
    # and Abnormal options were silently wrong.
    case params[:status]
    when "Abnormal"
      # Flagged for an attendance reason — lates/UT/OT/holidays, but not total
      # absences and not the data-entry gaps, which get their own filters.
      @daily_time_records = @daily_time_records.complete
                                               .where.not(abnormal_situation: [ nil, "" ])
                                               .where.not("abnormal_situation ILIKE ?", "%Absent%")
    when "Absence"
      @daily_time_records = @daily_time_records.complete
                                               .where("abnormal_situation ILIKE ?", "%Absent%")
    when "Incomplete"
      # Missing a punch: skipped by payroll entirely until someone fixes it.
      @daily_time_records = @daily_time_records.incomplete
    when "Normal"
      @daily_time_records = @daily_time_records.complete.where(abnormal_situation: [ nil, "" ])
    end

    # 5. Filter by Date Range
    if params[:start_date].present? && params[:end_date].present?
      @daily_time_records = @daily_time_records.where(date: params[:start_date]..params[:end_date])
    end

    # 6. PAGINATION: Wrap the filtered results
    # We show 20 records per page to keep loading times instant
    @pagy, @daily_time_records = pagy(@daily_time_records, limit: 20)
  end

  def show
  end

  def new
    @daily_time_record = DailyTimeRecord.new
  end

  def edit
  end

  def create
    @daily_time_record = DailyTimeRecord.new(daily_time_record_params)
    if @daily_time_record.save
      redirect_to @daily_time_record, notice: "Daily Time Record was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def update
    if @daily_time_record.update(daily_time_record_params)
      redirect_to @daily_time_record, notice: "Daily Time Record was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @daily_time_record.destroy
    redirect_to daily_time_records_path, notice: "Daily Time Record was successfully destroyed."
  end

  def import_file
    if params[:file].present?
      begin
        importer = DailyTimeRecordImporter.new(file: params[:file])
        importer.import
        redirect_to daily_time_records_path, notice: "DTRs imported successfully!"
      rescue => e
        redirect_to daily_time_records_path, alert: "Import failed: #{e.message}"
      end
    else
      redirect_to daily_time_records_path, alert: "Please attach a file."
    end
  end

  def import_google
    if params[:spreadsheet_id].present?
      begin
        importer = DailyTimeRecordImporter.new(google_sheet_id: params[:spreadsheet_id])
        importer.import
        redirect_to daily_time_records_path, notice: "Google Sheets sync successful!"
      rescue => e
        redirect_to daily_time_records_path, alert: "Sync failed: #{e.message}"
      end
    else
      redirect_to daily_time_records_path, alert: "Please provide a Google Sheet ID."
    end
  end

  # Sets a manual pay override on one day. Kept apart from #update so an override
  # can never be set as a side effect of an ordinary attendance edit, and so the
  # audit trail shows a deliberate act.
  #
  # Setting the override does NOT re-price the payroll — the operator re-generates
  # the period to apply it. That keeps one path to a payroll figure (generation)
  # rather than two, and the payslip flags the payroll as out of step meanwhile.
  def override
    if @daily_time_record.update(override_params.merge(override_cleared_at: nil))
      redirect_back fallback_location: daily_time_record_path(@daily_time_record),
                    notice: "Override saved for #{@daily_time_record.date.strftime('%b %-d')}. " \
                            "Re-generate the payroll to apply it."
    else
      redirect_back fallback_location: daily_time_record_path(@daily_time_record),
                    alert: @daily_time_record.errors.full_messages.to_sentence
    end
  end

  def remove_override
    @daily_time_record.clear_override!(mark: false)
    @daily_time_record.save!
    redirect_back fallback_location: daily_time_record_path(@daily_time_record),
                  notice: "Override removed. Re-generate the payroll to apply it."
  end

  private

  def override_params
    permitted = params.require(:daily_time_record).permit(
      :override_amount, :override_reason,
      :override_regular_minutes, :override_overtime_minutes, :override_night_diff_minutes
    )
    # Blank fields mean "not set", not zero — otherwise clearing the amount field
    # would pin the day to ₱0.00 rather than handing it back to the computation.
    permitted.to_h.transform_values { |v| v.presence }
  end

  def set_daily_time_record
    @daily_time_record = DailyTimeRecord.find(params[:id])
  end

  def daily_time_record_params
    params.require(:daily_time_record).permit(
      :employee_id, :date, :clock_in, :clock_out,
      :abnormal_situation, :late_minutes, :late_forgiven_minutes, :undertime_minutes, :overtime_minutes,
      :night_diff_minutes, :holiday_minutes, :total_work_minutes
    )
  end
end
