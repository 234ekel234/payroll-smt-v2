class AddUniqueIndexToDailyTimeRecords < ActiveRecord::Migration[8.1]
  # One employee, one record per day. A duplicate row double-counts its time
  # slices, so the day is paid twice and days_worked is inflated.
  #
  # The importer's find_or_initialize_by already avoids this on the happy path,
  # but nothing enforced it: a manual entry alongside an imported one, or two
  # imports racing, would both land.
  #
  # This migration refuses to run on data that already violates the rule rather
  # than merging or deleting rows itself — attendance is payroll evidence, and
  # which of two conflicting rows is correct is a human call.
  def up
    guard_against_null_dates!
    guard_against_duplicates!

    change_column_null :daily_time_records, :date, false
    add_index :daily_time_records, [ :employee_id, :date ], unique: true
  end

  def down
    remove_index :daily_time_records, [ :employee_id, :date ]
    change_column_null :daily_time_records, :date, true
  end

  private

  def guard_against_null_dates!
    count = select_value("SELECT count(*) FROM daily_time_records WHERE date IS NULL").to_i
    return if count.zero?

    raise <<~MSG
      #{count} daily_time_record(s) have no date and cannot be constrained.

      Inspect them with:
        DailyTimeRecord.where(date: nil)

      Give each one its correct date, or delete it if it is junk, then re-run
      this migration.
    MSG
  end

  def guard_against_duplicates!
    rows = select_all(<<~SQL).to_a
      SELECT employee_id, date, count(*) AS n
      FROM daily_time_records
      GROUP BY employee_id, date
      HAVING count(*) > 1
      ORDER BY n DESC
    SQL
    return if rows.empty?

    listing = rows.first(20).map { |r| "  employee_id=#{r['employee_id']} date=#{r['date']} rows=#{r['n']}" }
    listing << "  ...and #{rows.size - 20} more" if rows.size > 20

    raise <<~MSG
      #{rows.size} employee/date pair(s) already have duplicate time records, so a
      unique index cannot be created. These are double-paying the affected days.

      #{listing.join("\n")}

      Review each pair and keep the correct row, e.g.:
        DailyTimeRecord.where(employee_id: X, date: "YYYY-MM-DD").order(:updated_at)

      Then re-run this migration. Nothing is deleted automatically — attendance
      is payroll evidence.
    MSG
  end
end
