require "test_helper"

# End-to-end: a late clock-in is restored into a "whole" basic pay and deducted
# as an explicit "Late / UT" line item, leaving take-home identical to the pure
# minute-based computation.
class PayrollGeneratorLateTest < ActiveSupport::TestCase
  setup do
    # Build a dedicated employee (not the fixture, whose "time" shift columns
    # round-trip with a timezone shift under fixtures) so slicing is deterministic.
    @employee = Employee.create!(
      name: "Late Test", person_id: "LATE01", company: "SMT",
      status_of_employment: "Regular", basic_rate: 650.00, allowance_per_day: 50.00,
      payment_method: "cash", shift_start: "08:00:00", shift_end: "17:00:00",
      break_start: "12:00:00", break_end: "13:00:00",
      work_days: "{Monday,Tuesday,Wednesday,Thursday,Friday}"
    )
    @date       = Date.new(2026, 1, 5) # a Monday, not a holiday
    @start_date = @date
    @end_date   = @date
  end

  def generate!
    PayrollGenerator.new(start_date: @start_date, end_date: @end_date, employees: @employee).generate!
    @employee.payrolls.find_by(start_date: @start_date, end_date: @end_date)
  end

  test "late clock-in is added back into basic pay and deducted as a Late / UT line" do
    # Clock in 30 min late (08:30); a full day is 480 paid minutes (8h minus break).
    @employee.daily_time_records.create!(
      date: @date,
      clock_in:  Time.zone.local(2026, 1, 5, 8, 30),
      clock_out: Time.zone.local(2026, 1, 5, 17, 0)
    )

    hourly_rate    = @employee.basic_rate.to_f / 8.0
    expected_late  = (30 * hourly_rate / 60.0).round(2) # 30 late minutes restored

    payroll = generate!

    # Basic pay reflects the WHOLE scheduled day (650), not the reduced 7.5h.
    assert_in_delta @employee.basic_rate.to_f, payroll.basic_pay, 0.05

    late_line = payroll.payroll_deductions.find_by(label: "Late / UT")
    assert_not_nil late_line, "expected a Late / UT deduction line"
    assert_equal "adjustment", late_line.category
    assert_in_delta expected_late, late_line.amount, 0.05

    # Net-neutral: gross was inflated by exactly the late value that is now deducted,
    # so take-home equals the minute-based basic (7.5h) plus the day's allowance.
    minute_based_basic = (450 / 60.0) * hourly_rate
    expected_net = minute_based_basic + @employee.allowance_per_day.to_f
    assert_in_delta expected_net, payroll.net_pay, 0.05
  end

  test "early clock-out is added back into basic pay and deducted as a Late / UT line" do
    # Out 60 min early (16:00) — 420 of the day's 480 paid minutes worked.
    @employee.daily_time_records.create!(
      date: @date,
      clock_in:  Time.zone.local(2026, 1, 5, 8, 0),
      clock_out: Time.zone.local(2026, 1, 5, 16, 0)
    )

    hourly_rate  = @employee.basic_rate.to_f / 8.0
    expected_ut  = (60 * hourly_rate / 60.0).round(2)

    payroll = generate!

    assert_in_delta @employee.basic_rate.to_f, payroll.basic_pay, 0.05

    ut_line = payroll.payroll_deductions.find_by(label: "Late / UT")
    assert_not_nil ut_line, "expected a Late / UT deduction line"
    assert_in_delta expected_ut, ut_line.amount, 0.05

    minute_based_basic = (420 / 60.0) * hourly_rate
    expected_net = minute_based_basic + @employee.allowance_per_day.to_f
    assert_in_delta expected_net, payroll.net_pay, 0.05
  end

  test "late and undertime combine into a single Late / UT line" do
    @employee.daily_time_records.create!(
      date: @date,
      clock_in:  Time.zone.local(2026, 1, 5, 9, 0),
      clock_out: Time.zone.local(2026, 1, 5, 16, 0)
    )

    hourly_rate = @employee.basic_rate.to_f / 8.0
    payroll     = generate!

    assert_equal 1, payroll.payroll_deductions.where(label: "Late / UT").count
    # 60 late + 60 undertime restored at the plain hourly rate.
    assert_in_delta (120 * hourly_rate / 60.0).round(2),
                    payroll.payroll_deductions.find_by(label: "Late / UT").amount, 0.05
    assert_in_delta @employee.basic_rate.to_f, payroll.basic_pay, 0.05

    expected_net = (360 / 60.0) * hourly_rate + @employee.allowance_per_day.to_f
    assert_in_delta expected_net, payroll.net_pay, 0.05
  end

  test "rest day work produces no Late / UT line" do
    saturday = Date.new(2026, 1, 10)
    @start_date = @end_date = saturday
    @employee.daily_time_records.create!(
      date: saturday,
      clock_in:  Time.zone.local(2026, 1, 10, 10, 0),
      clock_out: Time.zone.local(2026, 1, 10, 15, 0)
    )

    payroll = generate!
    assert_nil payroll.payroll_deductions.find_by(label: "Late / UT")
    assert_in_delta 0.0, payroll.basic_pay.to_f, 0.05, "rest-day pay does not land in basic"
  end

  test "lateness within the grace is paid in full with no deduction" do
    # 3 minutes late — inside the 5-minute grace. The minutes are missing from the
    # paid slices, so the generator must restore them WITHOUT deducting, or the
    # "grace" would silently dock the employee anyway.
    @employee.daily_time_records.create!(
      date: @date,
      clock_in:  Time.zone.local(2026, 1, 5, 8, 3),
      clock_out: Time.zone.local(2026, 1, 5, 17, 0)
    )

    payroll = generate!

    assert_nil payroll.payroll_deductions.find_by(label: "Late / UT"),
               "grace-forgiven lateness must not be deducted"
    assert_in_delta @employee.basic_rate.to_f, payroll.basic_pay, 0.05,
                    "gross must still show the whole scheduled day"

    expected_net = @employee.basic_rate.to_f + @employee.allowance_per_day.to_f
    assert_in_delta expected_net, payroll.net_pay, 0.05, "a full day's pay, nothing docked"
  end

  test "lateness past the grace deducts every minute" do
    @employee.daily_time_records.create!(
      date: @date,
      clock_in:  Time.zone.local(2026, 1, 5, 8, 6),
      clock_out: Time.zone.local(2026, 1, 5, 17, 0)
    )

    hourly_rate = @employee.basic_rate.to_f / 8.0
    payroll     = generate!

    line = payroll.payroll_deductions.find_by(label: "Late / UT")
    assert_not_nil line
    assert_in_delta (6 * hourly_rate / 60.0).round(2), line.amount, 0.05,
                    "all 6 minutes, not just the 1 beyond grace"
    assert_in_delta @employee.basic_rate.to_f, payroll.basic_pay, 0.05
  end

  test "no Late / UT line when the employee is on time" do
    @employee.daily_time_records.create!(
      date: @date,
      clock_in:  Time.zone.local(2026, 1, 5, 8, 0),
      clock_out: Time.zone.local(2026, 1, 5, 17, 0)
    )

    payroll = generate!
    assert_nil payroll.payroll_deductions.find_by(label: "Late / UT")
  end
end
