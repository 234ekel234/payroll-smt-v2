require "test_helper"

class PayrollGeneratorTest < ActiveSupport::TestCase
  # A time record missing either punch is a data-entry gap, not a day worked.
  # Payroll counted the ROW rather than the work, so an empty record awarded a
  # full day's allowance and inflated days_worked off nothing at all.
  setup do
    PayMultiplier.find_or_create_by!(code: "REGULAR") do |m|
      m.name = "Regular"
      m.base_multiplier = 1.0
      m.rest_day = false
      m.overtime = false
      m.holiday_type = "none"
    end

    @employee = Employee.create!(
      name: "Generator Subject",
      person_id: "TPG001",
      basic_rate: 800.0,
      allowance_per_day: 100.0,
      shift_start: "08:00:00",
      shift_end: "17:00:00",
      break_start: "12:00:00",
      break_end: "13:00:00",
      work_days: Date::DAYNAMES
    )
    @start_date = Date.new(2026, 4, 6)
    @end_date   = Date.new(2026, 4, 10)
  end

  def worked_day(date)
    DailyTimeRecord.create!(
      employee: @employee,
      date: date,
      clock_in:  Time.zone.local(date.year, date.month, date.day, 8, 0),
      clock_out: Time.zone.local(date.year, date.month, date.day, 17, 0)
    )
  end

  def empty_day(date)
    DailyTimeRecord.create!(employee: @employee, date: date)
  end

  def generate
    generator = PayrollGenerator.new(start_date: @start_date, end_date: @end_date, employees: [ @employee ])
    generator.generate!
    [ generator, Payroll.find_by(employee: @employee, start_date: @start_date) ]
  end

  test "an empty time record is not a day worked and draws no allowance" do
    worked_day(@start_date)
    empty_day(@start_date + 1)

    _generator, payroll = generate

    assert_equal 1, payroll.days_worked, "the empty record must not count as a day worked"
    assert_equal 100.0, payroll.allowance.to_f, "allowance is per day worked, not per row"
    assert_equal 900.0, payroll.gross_pay.to_f, "one full day plus one day's allowance"
  end

  test "a period of nothing but empty records pays nothing" do
    empty_day(@start_date)
    empty_day(@start_date + 1)

    _generator, payroll = generate

    assert_equal 0, payroll.days_worked
    assert_equal 0.0, payroll.allowance.to_f
    assert_equal 0.0, payroll.gross_pay.to_f
  end

  test "skipped records are counted so the caller can flag them" do
    worked_day(@start_date)
    empty_day(@start_date + 1)
    empty_day(@start_date + 2)

    generator, _payroll = generate

    assert_equal 2, generator.skipped_incomplete_count
  end

  test "a fully attended period reports nothing skipped" do
    worked_day(@start_date)
    worked_day(@start_date + 1)

    generator, payroll = generate

    assert_equal 0, generator.skipped_incomplete_count
    assert_equal 2, payroll.days_worked
  end

  # --- NIGHT DIFFERENTIAL ---
  # A flat 10% of the BASE hourly rate per night hour, added on top of whatever
  # the hour earns. It used to be multiplied by the slice's premium, so the same
  # hour of darkness was worth more on a premium day than on an ordinary one.
  def night_shift_employee(work_days:)
    Employee.create!(
      name: "Night Worker",
      person_id: "TPG-ND-#{work_days.size}",
      basic_rate: 800.0, # ₱100/hr
      shift_start: "22:00:00",
      shift_end: "06:00:00",
      work_days: work_days
    )
  end

  def night_shift_on(employee, date)
    DailyTimeRecord.create!(
      employee: employee,
      date: date,
      clock_in:  Time.zone.local(date.year, date.month, date.day, 22, 0),
      clock_out: Time.zone.local(date.year, date.month, date.day, 22, 0) + 8.hours
    )
  end

  test "night differential on an ordinary day is ten percent of the base rate" do
    employee = night_shift_employee(work_days: Date::DAYNAMES)
    night_shift_on(employee, @start_date)

    PayrollGenerator.new(start_date: @start_date, end_date: @end_date, employees: [ employee ]).generate!
    payroll = Payroll.find_by(employee: employee, start_date: @start_date)

    # 8 night hours x ₱100 x 10%
    assert_equal 80.0, payroll.night_diff_pay.to_f
  end

  test "night differential does not compound with the day's premium" do
    # Same eight night hours, but on a rest day paying 130%. The differential is
    # the same flat ₱80 — previously it was ₱104 (₱100 x 1.30 x 10%).
    employee = night_shift_employee(work_days: Date::DAYNAMES[1..5])
    saturday = Date.new(2026, 4, 11)
    night_shift_on(employee, saturday)

    generator = PayrollGenerator.new(start_date: saturday, end_date: saturday, employees: [ employee ])
    generator.generate!
    payroll = Payroll.find_by(employee: employee, start_date: saturday)

    assert_equal 1040.0, payroll.rest_day_pay.to_f, "8h at the 130% rest-day rate"
    assert_equal 80.0, payroll.night_diff_pay.to_f, "the differential is flat, not 130% x 10%"
    assert_equal 1120.0, payroll.gross_pay.to_f
  end

  test "stale minute counters on an incomplete record are ignored" do
    # Rows written before the reset fix can still carry counters from when they
    # had punches. Reading them would restore pay for a day that isn't paid.
    record = empty_day(@start_date)
    record.update_columns(late_minutes: 120, undertime_minutes: 60)

    _generator, payroll = generate

    assert_equal 0.0, payroll.basic_pay.to_f
    assert_equal 0.0, payroll.gross_pay.to_f
  end
end
