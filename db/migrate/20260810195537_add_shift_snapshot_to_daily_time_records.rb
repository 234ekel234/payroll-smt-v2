# A time record is evidence of a day that was already worked, so the schedule it
# was measured against belongs ON the record — not resolved live from the
# employee every time. Without this, editing a Shift template or an employee's
# hours silently re-prices history the moment any old DTR is re-saved: the same
# punches would slice against a schedule that did not exist on the day.
#
# Backfilled from the schedule currently in force (via the Shift template when
# assigned, falling back to the employee's own columns — the same two-level
# resolution Employee#effective_shift_start does), which is the best available
# reading of history and stops any further drift from here on.
class AddShiftSnapshotToDailyTimeRecords < ActiveRecord::Migration[8.1]
  def up
    add_column :daily_time_records, :shift_start, :time
    add_column :daily_time_records, :shift_end, :time
    add_column :daily_time_records, :break_start, :time
    add_column :daily_time_records, :break_end, :time
    # work_days drives rest-day classification, which sets the premium rate — it is
    # as much a part of "the shift" as the hours are.
    add_column :daily_time_records, :shift_work_days, :text, array: true

    execute <<~SQL
      UPDATE daily_time_records d
         SET shift_start     = COALESCE(s.shift_start, e.shift_start),
             shift_end       = COALESCE(s.shift_end,   e.shift_end),
             break_start     = COALESCE(s.break_start, e.break_start),
             break_end       = COALESCE(s.break_end,   e.break_end),
             shift_work_days = e.work_days
        FROM employees e
        LEFT JOIN shifts s ON s.id = e.shift_id
       WHERE d.employee_id = e.id
    SQL
  end

  def down
    remove_column :daily_time_records, :shift_start
    remove_column :daily_time_records, :shift_end
    remove_column :daily_time_records, :break_start
    remove_column :daily_time_records, :break_end
    remove_column :daily_time_records, :shift_work_days
  end
end
