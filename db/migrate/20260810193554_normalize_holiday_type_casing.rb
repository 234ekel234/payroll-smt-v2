# Holiday#holiday_type is canonically lowercase (Holiday::TYPES), but the
# normalize callback used to be a before_save — which runs AFTER validation — so
# it never rescued the form's own "Regular" / "Special Non-Working" options and
# rows seeded before the validation kept their original casing.
#
# That casing was not cosmetic: PayrollGenerator#absent_holiday_pay and
# lib/tasks/payroll.rake both query `holiday_type: "regular"`, which matched zero
# rows in Postgres, so the day-before regular-holiday rule never paid out. The
# slicer only escaped it by calling .downcase defensively.
class NormalizeHolidayTypeCasing < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE holidays
         SET holiday_type = LOWER(TRIM(holiday_type))
       WHERE holiday_type IS NOT NULL
         AND holiday_type <> LOWER(TRIM(holiday_type))
    SQL
  end

  # Casing carried no meaning, so there is nothing to restore.
  def down
    # no-op
  end
end
