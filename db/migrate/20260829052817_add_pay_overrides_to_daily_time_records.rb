# Manual per-day pay overrides.
#
# These live on the time record, not on the payroll or the time slices, because
# both of those are rebuilt wholesale: PayrollGenerator destroys and recreates
# draft payrolls on every run, and saving a DTR destroys and rebuilds its slices.
# An override stored in either place would silently vanish on the next run.
class AddPayOverridesToDailyTimeRecords < ActiveRecord::Migration[8.1]
  def change
    change_table :daily_time_records, bulk: true do |t|
      # Minute overrides. When any of the three is set, all three are taken from
      # the override (nil reads as 0) and replace the day's slices for pay — the
      # day becomes "this many regular / overtime / night minutes", priced through
      # the normal multipliers so the rate table still governs the money.
      t.integer :override_regular_minutes
      t.integer :override_overtime_minutes
      t.integer :override_night_diff_minutes

      # The escape hatch: a flat figure for the whole day, for cases the rate
      # table cannot express. Takes precedence over the minute overrides.
      t.decimal :override_amount, precision: 12, scale: 2

      # Required whenever an override is set — a manual change to pay has to carry
      # its justification, and PaperTrail records who made it and when.
      t.string :override_reason

      # Set when a punch correction discards an override, so the day can be
      # surfaced for review instead of quietly reverting to the computed figure.
      t.datetime :override_cleared_at
    end
  end
end
