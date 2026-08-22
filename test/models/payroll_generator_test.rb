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

  # --- The hourly rate is the daily rate over the day's SCHEDULED paid hours ---
  # A hardcoded /8 paid a longer-rostered day more than one daily rate for one
  # day's work, with no overtime recorded and nothing on the payslip to show it.

  def long_shift_employee(person_id: "TPG-LONG")
    Employee.create!(
      name: "Long Shift", person_id: person_id, basic_rate: 800.0, allowance_per_day: 0.0,
      shift_start: "06:00:00", shift_end: "18:00:00",     # 12h span
      break_start: "12:00:00", break_end: "13:00:00",     # less 1h unpaid = 11 paid hours
      work_days: Date::DAYNAMES
    )
  end

  def full_day_for(employee, date, from:, to:)
    DailyTimeRecord.create!(
      employee: employee, date: date,
      clock_in:  Time.zone.local(date.year, date.month, date.day, from, 0),
      clock_out: Time.zone.local(date.year, date.month, date.day, to, 0)
    )
  end

  test "a full scheduled day pays exactly one daily rate, whatever its length" do
    employee = long_shift_employee
    full_day_for(employee, @start_date, from: 6, to: 18)

    PayrollGenerator.new(start_date: @start_date, end_date: @end_date, employees: [ employee ]).generate!
    payroll = Payroll.find_by(employee: employee, start_date: @start_date)

    # 660 paid minutes at 800/11 = 72.7273/hr. At the old /8 this was ₱1,100.
    assert_equal 800.0, payroll.gross_pay.to_f
  end

  test "an eight-hour day is unchanged by the dynamic divisor" do
    @employee.update!(allowance_per_day: 0.0)
    worked_day(@start_date)

    _generator, payroll = generate

    assert_equal 800.0, payroll.gross_pay.to_f
  end

  test "each day in a period is priced on its own schedule" do
    employee = long_shift_employee
    full_day_for(employee, @start_date, from: 6, to: 18) # 11 paid hours
    # A second day snapshotting a shorter schedule — a period may straddle a change.
    DailyTimeRecord.create!(
      employee: employee, date: @start_date + 1,
      clock_in:  Time.zone.local(@start_date.year, @start_date.month, @start_date.day + 1, 8, 0),
      clock_out: Time.zone.local(@start_date.year, @start_date.month, @start_date.day + 1, 17, 0),
      shift_start: "08:00:00", shift_end: "17:00:00",
      break_start: "12:00:00", break_end: "13:00:00",
      shift_work_days: Date::DAYNAMES
    )

    PayrollGenerator.new(start_date: @start_date, end_date: @end_date, employees: [ employee ]).generate!
    payroll = Payroll.find_by(employee: employee, start_date: @start_date)

    assert_equal 1600.0, payroll.gross_pay.to_f, "two full days, each worth one daily rate"
  end

  # --- The payslip must reconcile against itself ---
  # Only gross_pay and net_pay carry scale: 2 in the schema. The component columns
  # have no scale, so they stored raw float arithmetic (basic_pay 6110.005,
  # overtime_pay 39.16666666666666) while the payslip printed each line rounded —
  # and the printed lines did not add up to the printed total.

  COMPONENTS = %i[basic_pay allowance overtime_pay rest_day_pay holiday_pay night_diff_pay].freeze

  def assert_payslip_reconciles(payroll, message)
    printed = COMPONENTS.sum { |c| payroll.public_send(c).to_f.round(2) }
    assert_equal payroll.gross_pay.to_f, printed.round(2), message
  end

  test "every pay component is stored rounded to centavos" do
    # 210 minutes of undertime at 470/day: 210 x 58.75/60 = 205.625, which rounds
    # to 205.63 on the restore and left basic_pay holding 6110.005.
    employee = Employee.create!(
      name: "Centavo", person_id: "TPG-CENT", basic_rate: 470.0, allowance_per_day: 20.0,
      shift_start: "08:00:00", shift_end: "17:00:00",
      break_start: "12:00:00", break_end: "13:00:00", work_days: Date::DAYNAMES
    )
    dates = (0..12).map { |i| @start_date + i }
    dates.each_with_index do |date, i|
      out_hour, out_min = case i
      when 0    then [ 17, 32 ] # 32 minutes of overtime, once
      when 1..7 then [ 16, 30 ] # 30 min short x 7 = 210 min undertime
      else           [ 17, 0 ]
      end
      DailyTimeRecord.create!(
        employee: employee, date: date,
        clock_in:  Time.zone.local(date.year, date.month, date.day, 8, 0),
        clock_out: Time.zone.local(date.year, date.month, date.day, out_hour, out_min)
      )
    end

    # Precondition: this is the shape that produced basic_pay 6110.005 in the wild.
    assert_equal 210, employee.daily_time_records.sum(:undertime_minutes)
    assert_equal 32,  employee.daily_time_records.sum(:overtime_minutes)

    PayrollGenerator.new(start_date: dates.first, end_date: dates.last, employees: [ employee ]).generate!
    payroll = Payroll.find_by(employee: employee, start_date: dates.first)

    COMPONENTS.each do |component|
      value = payroll.public_send(component).to_f
      assert_equal value.round(2), value, "#{component} was stored unrounded: #{value}"
    end
    assert_payslip_reconciles payroll, "the printed earnings lines must add up to gross"
  end

  test "the payslip reconciles across premium days and night differential" do
    employee = night_shift_employee(work_days: Date::DAYNAMES[1..5])
    night_shift_on(employee, @start_date)          # ordinary day, night hours
    night_shift_on(employee, Date.new(2026, 4, 11)) # a Saturday — rest day

    PayrollGenerator.new(start_date: @start_date, end_date: Date.new(2026, 4, 11),
                         employees: [ employee ]).generate!
    payroll = Payroll.find_by(employee: employee, start_date: @start_date)

    assert_payslip_reconciles payroll, "night differential and rest-day pay must reconcile too"
  end

  test "tardiness on a long day is valued at that day's rate and stays net-neutral" do
    employee = long_shift_employee
    # 45 min late, 30 min early out — 75 paid minutes lost from an 11-hour day.
    DailyTimeRecord.create!(
      employee: employee, date: @start_date,
      clock_in:  Time.zone.local(@start_date.year, @start_date.month, @start_date.day, 6, 45),
      clock_out: Time.zone.local(@start_date.year, @start_date.month, @start_date.day, 17, 30)
    )

    PayrollGenerator.new(start_date: @start_date, end_date: @end_date, employees: [ employee ]).generate!
    payroll = Payroll.find_by(employee: employee, start_date: @start_date)

    # Gross is restored to the whole scheduled day...
    assert_equal 800.0, payroll.gross_pay.to_f
    # ...and the deduction is 75 min at 800/11/60, not at the old 800/8/60 (₱125).
    assert_in_delta 90.91, payroll.late_ut_amount, 0.01
  end
end
