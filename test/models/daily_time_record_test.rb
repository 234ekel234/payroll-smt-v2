require "test_helper"

class DailyTimeRecordTest < ActiveSupport::TestCase
  # One employee, one record per day. A duplicate double-counts its time slices,
  # so PayrollGenerator pays the day twice and days_worked is inflated.
  setup do
    @employee = Employee.create!(name: "DTR Uniqueness", person_id: "TDTR001", basic_rate: 500)
    @date = Date.new(2026, 3, 10)
  end

  def record_for(date = @date, employee: @employee)
    DailyTimeRecord.new(
      employee: employee,
      date: date,
      clock_in: Time.zone.local(date.year, date.month, date.day, 8, 0),
      clock_out: Time.zone.local(date.year, date.month, date.day, 17, 0)
    )
  end

  test "a second record for the same employee and day is rejected" do
    assert record_for.save

    dupe = record_for
    assert_not dupe.save
    assert_includes dupe.errors.full_messages.join, "already has a time record for this employee"
  end

  test "the database refuses a duplicate even when validation is skipped" do
    record_for.save!

    assert_raises(ActiveRecord::RecordNotUnique) do
      record_for.save!(validate: false)
    end
  end

  test "the same day for a different employee is fine" do
    other = Employee.create!(name: "Other", person_id: "TDTR002", basic_rate: 500)
    assert record_for.save
    assert record_for(employee: other).save
  end

  # --- CLEARING PUNCHES ---
  # Blanking a clock-out is how HR corrects a bad import. The attendance callback
  # used to return early on a missing punch, which skipped the CLEANUP as well as
  # the calculation: the previous run's slices and minute counters survived, so
  # PayrollGenerator still paid the day in full off stale data.
  # The slicer needs a schedule before it will produce anything to go stale.
  def give_employee_a_shift
    @employee.update!(shift_start: "08:00:00", shift_end: "17:00:00", work_days: Date::DAYNAMES)
  end

  test "clearing a clock-out removes the slices and zeroes the counters" do
    give_employee_a_shift
    dtr = record_for
    dtr.clock_in = Time.zone.local(@date.year, @date.month, @date.day, 9, 0) # 60 min late
    dtr.save!

    assert_operator dtr.time_slices.count, :>, 0, "precondition: the day has slices"

    dtr.update!(clock_out: nil)
    dtr.reload

    assert_equal 0, dtr.time_slices.count, "stale slices would still be paid"
    assert_equal 0, dtr.late_minutes
    assert_equal 0, dtr.undertime_minutes
    assert_equal 0, dtr.overtime_minutes
  end

  test "clearing a clock-in also resets the record" do
    give_employee_a_shift
    dtr = record_for
    dtr.save!
    assert_operator dtr.time_slices.count, :>, 0

    dtr.update!(clock_in: nil)

    assert_equal 0, dtr.reload.time_slices.count
  end

  # --- SHIFT SNAPSHOT ---
  # A time record is evidence of a day already worked, so it carries its own copy
  # of the schedule it was measured against. Editing a Shift template or an
  # employee's hours must never re-price history — and it would, the moment the
  # record was re-saved for any reason, if the slicer resolved the schedule live.
  test "a new record captures the employee's schedule" do
    give_employee_a_shift
    dtr = record_for
    dtr.save!

    assert_equal "08:00", dtr.shift_start.strftime("%H:%M")
    assert_equal "17:00", dtr.shift_end.strftime("%H:%M")
    assert_equal Date::DAYNAMES, dtr.shift_work_days
  end

  test "a record captures the Shift template when one is assigned" do
    shift = Shift.create!(name: "Snapshot Shift", shift_start: "07:00", shift_end: "16:00")
    @employee.update!(shift: shift, work_days: Date::DAYNAMES)
    dtr = record_for
    dtr.save!

    assert_equal "07:00", dtr.shift_start.strftime("%H:%M")
    assert_equal "16:00", dtr.shift_end.strftime("%H:%M")
  end

  test "editing the shift does not re-price an existing record when it is re-saved" do
    shift = Shift.create!(name: "Snapshot Shift", shift_start: "08:00", shift_end: "17:00")
    @employee.update!(shift: shift, work_days: Date::DAYNAMES)
    dtr = record_for
    dtr.save!
    assert_equal 0, dtr.late_minutes, "precondition: an 08:00 arrival is on time"

    # HR moves everyone to an earlier shift.
    shift.update!(shift_start: "06:00", shift_end: "15:00")

    # Re-saving the OLD record for an unrelated reason must not re-price the day.
    dtr.update!(clock_out: dtr.clock_out + 1.minute)

    assert_equal 0, dtr.reload.late_minutes,
                 "the day was worked under the 08:00 shift; the new one must not make it late"
  end

  test "a record created after the change captures the new schedule" do
    shift = Shift.create!(name: "Snapshot Shift", shift_start: "08:00", shift_end: "17:00")
    @employee.update!(shift: shift, work_days: Date::DAYNAMES)
    record_for.save!

    shift.update!(shift_start: "06:00", shift_end: "15:00")
    later = record_for(@date + 1)
    later.save!

    assert_equal "06:00", later.shift_start.strftime("%H:%M")
    assert_equal 120, later.late_minutes, "an 08:00 arrival is two hours into a 06:00 shift"
  end

  test "changing work days does not reclassify a day already worked" do
    @employee.update!(shift_start: "08:00:00", shift_end: "17:00:00", work_days: Date::DAYNAMES[1..5])
    saturday = Date.new(2026, 3, 14)
    dtr = record_for(saturday)
    dtr.save!
    assert_equal [ true ], dtr.time_slices.pluck(:rest_day).uniq, "precondition: Saturday is a rest day"

    @employee.update!(work_days: Date::DAYNAMES) # Saturday becomes a work day
    dtr.update!(clock_out: dtr.clock_out + 1.minute)

    assert_equal [ true ], dtr.reload.time_slices.pluck(:rest_day).uniq,
                 "the day was worked as a rest day and stays one"
  end

  test "a day worked without a break does not acquire one when the employee gains a break" do
    # The fallback is per-RECORD, not per-column: a nil break on a snapshotted row
    # means "this day had no break". Falling back column-by-column could not tell
    # that apart from "not snapshotted", so adding a break to the employee later
    # retroactively deducted an hour from a day worked without one.
    @employee.update!(shift_start: "08:00:00", shift_end: "17:00:00",
                      break_start: nil, break_end: nil, work_days: Date::DAYNAMES)
    dtr = record_for
    dtr.save!
    assert_equal 540, dtr.time_slices.sum(:minutes), "precondition: a full 9h day, no break"

    @employee.update!(break_start: "12:00:00", break_end: "13:00:00")
    dtr.update!(clock_out: dtr.clock_out + 1.minute)

    assert_equal 540, dtr.reload.time_slices.sum(:minutes),
                 "a break that did not exist that day must not be deducted"
  end

  test "a record without a snapshot falls back to the employee's schedule" do
    give_employee_a_shift
    dtr = record_for
    dtr.save!
    dtr.update_columns(shift_start: nil, shift_end: nil, shift_work_days: nil)

    assert_equal @employee.shift_start_time, dtr.reload.scheduled_shift_start
    assert_equal @employee.work_days, dtr.scheduled_work_days
  end

  # --- INCOMPLETE RECORDS ---
  # A missing punch is a data-entry gap, not an attendance outcome. It must be
  # flagged distinctly so it reads as "fix me", not as a day the employee was out.
  test "a record missing a punch is incomplete and flagged as such" do
    give_employee_a_shift
    dtr = DailyTimeRecord.create!(employee: @employee, date: @date)

    assert dtr.incomplete?
    assert_equal "Incomplete", dtr.abnormal_situation
  end

  test "a record missing only the clock-out is incomplete" do
    give_employee_a_shift
    dtr = DailyTimeRecord.create!(
      employee: @employee,
      date: @date,
      clock_in: Time.zone.local(@date.year, @date.month, @date.day, 8, 0)
    )

    assert dtr.incomplete?
    assert_equal "Incomplete", dtr.abnormal_situation
  end

  test "a fully punched record is complete and not flagged incomplete" do
    give_employee_a_shift
    dtr = record_for
    dtr.save!

    assert_not dtr.incomplete?
    assert_not_equal "Incomplete", dtr.abnormal_situation
  end

  test "the complete and incomplete scopes partition the records" do
    give_employee_a_shift
    complete = record_for
    complete.save!
    missing = DailyTimeRecord.create!(employee: @employee, date: @date + 1)

    assert_includes DailyTimeRecord.complete, complete
    assert_not_includes DailyTimeRecord.complete, missing
    assert_includes DailyTimeRecord.incomplete, missing
    assert_not_includes DailyTimeRecord.incomplete, complete
  end

  # --- ZERO-LENGTH PUNCH ---
  # A clock-out equal to the clock-in is a double scan or a bad row, not an
  # overnight shift. Rolling it forward a day made it a 24-hour span that sliced
  # out roughly fifteen paid hours.
  test "a clock-out equal to the clock-in is not treated as an overnight shift" do
    at = Time.zone.local(@date.year, @date.month, @date.day, 8, 0)
    dtr = DailyTimeRecord.create!(employee: @employee, date: @date, clock_in: at, clock_out: at)

    assert_equal at, dtr.clock_out, "the punch must not roll forward a day"
    assert_equal 0, dtr.time_slices.sum(:minutes)
  end

  test "a clock-out genuinely before the clock-in still rolls forward" do
    dtr = DailyTimeRecord.create!(
      employee: @employee,
      date: @date,
      clock_in:  Time.zone.local(@date.year, @date.month, @date.day, 22, 0),
      clock_out: Time.zone.local(@date.year, @date.month, @date.day, 6, 0)
    )

    assert_equal @date + 1, dtr.clock_out.to_date
  end

  test "a different day for the same employee is fine" do
    assert record_for.save
    assert record_for(@date + 1.day).save
  end

  test "updating an existing record does not trip its own uniqueness check" do
    record = record_for
    record.save!

    record.clock_out = Time.zone.local(@date.year, @date.month, @date.day, 19, 0)
    assert record.save, record.errors.full_messages.join(", ")
  end

  test "a record without a date is rejected" do
    record = record_for
    record.date = nil

    assert_not record.save
    assert_includes record.errors[:date], "can't be blank"
  end

  # --- The day's pay basis (divisor for the hourly rate) ---
  # basic_rate buys one full SCHEDULED day, so the divisor is the paid length of
  # that day's schedule. Read from the snapshot, never the employee live.

  def record_with_schedule(**schedule)
    record = record_for
    record.assign_attributes({ shift_work_days: Date::DAYNAMES }.merge(schedule))
    record
  end

  test "paid minutes are the shift span less the unpaid break" do
    record = record_with_schedule(
      shift_start: "06:00:00", shift_end: "18:00:00",
      break_start: "12:00:00", break_end: "13:00:00"
    )

    assert_equal 660, record.scheduled_paid_minutes, "12h span less a 1h break"
    assert_in_delta 72.73, record.hourly_rate(800), 0.01
  end

  test "a shift with no break is paid across its whole span" do
    record = record_with_schedule(shift_start: "08:00:00", shift_end: "16:00:00")

    assert_equal 480, record.scheduled_paid_minutes
    assert_equal 100.0, record.hourly_rate(800)
  end

  test "an overnight shift spans midnight rather than measuring backwards" do
    record = record_with_schedule(
      shift_start: "22:00:00", shift_end: "06:00:00",
      break_start: "02:00:00", break_end: "03:00:00"
    )

    assert_equal 420, record.scheduled_paid_minutes, "8h across midnight less a 1h break"
  end

  test "a break outside the shift does not reduce paid time" do
    record = record_with_schedule(
      shift_start: "08:00:00", shift_end: "12:00:00",
      break_start: "14:00:00", break_end: "15:00:00"
    )

    assert_equal 240, record.scheduled_paid_minutes, "only a break INSIDE the shift is unpaid"
  end

  test "a record with no usable schedule falls back to a standard eight-hour day" do
    record = record_for # no snapshot, and the employee has no shift either

    assert_nil record.scheduled_paid_minutes
    assert_equal DailyTimeRecord::DEFAULT_PAID_MINUTES, record.paid_minutes_basis
    assert_equal 100.0, record.hourly_rate(800), "never divides the rate by zero"
  end

  # Both normalizations use strictly less-than, exactly as TimeSlicerService does.
  # With `<=`, an end EQUAL to its start was read as a rollover to the next day.

  test "a zero-length break removes nothing from the paid day" do
    record = record_with_schedule(
      shift_start: "08:00:00", shift_end: "17:00:00",
      break_start: "12:00:00", break_end: "12:00:00"
    )

    assert_equal 540, record.scheduled_paid_minutes,
                 "a break with no duration is not a 21-hour break"
    assert_equal 88.89, record.hourly_rate(800).round(2)
  end

  test "a zero-length shift falls back rather than pricing a 24-hour day" do
    record = record_with_schedule(
      shift_start: "08:00:00", shift_end: "08:00:00",
      break_start: "12:00:00", break_end: "13:00:00"
    )

    assert_nil record.scheduled_paid_minutes
    assert_equal DailyTimeRecord::DEFAULT_PAID_MINUTES, record.paid_minutes_basis
  end

  test "the basis matches the minutes the slicer actually produces" do
    # The invariant the divisor exists to serve: a full scheduled day must pay
    # exactly one daily rate, so the divisor and the slice total have to agree.
    [ [ "08:00:00", "17:00:00", "12:00:00", "13:00:00", 8, 17 ],
      [ "08:00:00", "17:00:00", "12:00:00", "12:00:00", 8, 17 ],
      [ "08:00:00", "17:00:00", nil,        nil,        8, 17 ],
      [ "22:00:00", "06:00:00", "02:00:00", "03:00:00", 22, 6 ] ].each do |ss, se, bs, be, in_h, out_h|
      record = record_with_schedule(shift_start: ss, shift_end: se, break_start: bs, break_end: be)
      record.clock_in  = Time.zone.local(@date.year, @date.month, @date.day, in_h, 0)
      record.clock_out = Time.zone.local(@date.year, @date.month, @date.day, out_h, 0)
      record.clock_out += 1.day if record.clock_out < record.clock_in

      assert_equal record.paid_minutes_basis,
                   TimeSlicerService.new(record).run[:total_work_minutes],
                   "#{ss}-#{se} break #{bs.inspect}-#{be.inspect}: divisor and slices disagree"
    end
  end

  test "a break longer than the shift cannot produce a zero or negative basis" do
    record = record_with_schedule(
      shift_start: "08:00:00", shift_end: "09:00:00",
      break_start: "08:00:00", break_end: "09:00:00"
    )

    assert_nil record.scheduled_paid_minutes
    assert_equal DailyTimeRecord::DEFAULT_PAID_MINUTES, record.paid_minutes_basis
  end

  test "the basis comes from the snapshot, so a shift change never re-prices the day" do
    give_employee_a_shift # 08:00-17:00, no break => 540 paid minutes
    dtr = record_for
    dtr.save!
    assert_equal 540, dtr.scheduled_paid_minutes

    @employee.update!(shift_start: "06:00:00", shift_end: "18:00:00")
    dtr.reload

    assert_equal 540, dtr.scheduled_paid_minutes, "the day keeps the schedule it was worked under"
  end

  # --- MANUAL PAY OVERRIDE ---
  # An override replaces a day's computed pay. It lives on the record because both
  # payrolls and time slices are rebuilt wholesale and would lose it.

  test "an override requires a reason" do
    record = record_for
    record.override_amount = 500

    assert_not record.valid?
    assert_includes record.errors[:override_reason], "is required when overriding a day's pay"

    record.override_reason = "approved by manager"
    assert record.valid?
  end

  test "negative overrides are rejected" do
    record = record_for
    record.override_reason = "test"

    record.override_amount = -1
    assert_not record.valid?

    record.override_amount = nil
    record.override_regular_minutes = -5
    assert_not record.valid?
  end

  test "minute overrides describe the day whole, so a blank field reads as zero" do
    give_employee_a_shift
    record = record_for
    record.save!
    assert_equal record.overtime_minutes.to_i, record.effective_overtime_minutes

    record.update!(override_regular_minutes: 480, override_reason: "agreed")

    assert_equal 480, record.effective_regular_minutes
    assert_equal 0, record.effective_overtime_minutes, "an unset bucket is zero, not the computed value"
    assert_equal 0, record.effective_night_diff_minutes
  end

  test "correcting the punches discards the override and flags the day" do
    give_employee_a_shift
    record = record_for
    record.save!
    record.update!(override_amount: 950, override_reason: "approved")
    assert record.overridden?

    record.update!(clock_out: Time.zone.local(@date.year, @date.month, @date.day, 16, 0))
    record.reload

    assert_not record.overridden?, "a stale figure must not outlive the punches it was based on"
    assert_nil record.override_amount
    assert_nil record.override_reason
    assert record.override_recently_cleared?, "the day is flagged so it can be reviewed"
  end

  test "an unrelated save keeps the override" do
    give_employee_a_shift
    record = record_for
    record.save!
    record.update!(override_amount: 950, override_reason: "approved")

    record.update!(abnormal_situation: "Noted")
    record.reload

    assert record.overridden?, "only a punch change invalidates an override"
    assert_equal 950.0, record.override_amount.to_f
  end
end
