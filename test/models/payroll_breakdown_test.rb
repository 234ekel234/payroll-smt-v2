require "test_helper"

# The per-day breakdown must be a decomposition of the payroll, not a second
# opinion about it. Every test here asserts the rows add back up.
class PayrollBreakdownTest < ActiveSupport::TestCase
  setup do
    %w[REGULAR OD-OT RD RH RH-OT].each_with_index do |code, i|
      PayMultiplier.find_or_create_by!(code: code) do |m|
        m.name = code
        m.base_multiplier = [ 1.0, 1.25, 1.30, 2.0, 2.60 ][i]
        m.rest_day = code.include?("RD")
        m.overtime = code.include?("OT")
        m.holiday_type = code.start_with?("RH") ? "regular" : "none"
      end
    end

    @employee = Employee.create!(
      name: "Breakdown Subject", person_id: "TBD-SVC",
      basic_rate: 470.0, allowance_per_day: 20.0,
      shift_start: "08:00:00", shift_end: "17:00:00",
      break_start: "12:00:00", break_end: "13:00:00",
      work_days: Date::DAYNAMES[1..6] # Sunday is a rest day
    )
  end

  def punch(date, clock_in, clock_out)
    DailyTimeRecord.create!(
      employee: @employee, date: date,
      clock_in:  clock_in  && Time.zone.parse("#{date} #{clock_in}"),
      clock_out: clock_out && Time.zone.parse("#{date} #{clock_out}")
    )
  end

  def generate(from, to)
    PayrollGenerator.new(start_date: from, end_date: to, employees: [ @employee ]).generate!
    Payroll.find_by(employee: @employee, start_date: from)
  end

  test "a single ordinary day is the whole of the payroll's day earnings" do
    date = Date.new(2026, 4, 6) # Monday
    punch(date, "08:00", "17:00")

    breakdown = PayrollBreakdown.new(generate(date, date))

    assert_equal 1, breakdown.rows.size
    assert_equal 470.0, breakdown.total
    assert breakdown.reconciles?, "difference was #{breakdown.difference}"
  end

  test "rows reconcile across ordinary, rest, holiday, overtime and tardy days" do
    Holiday.find_or_create_by!(date: Date.new(2026, 4, 9)) do |h|
      h.name = "Test Regular Holiday"
      h.holiday_type = "regular"
    end
    punch(Date.new(2026, 4, 5), "08:00", "17:00") # Sunday — rest day
    punch(Date.new(2026, 4, 6), "08:00", "17:00") # full ordinary day
    punch(Date.new(2026, 4, 7), "08:30", "16:30") # late 30 + undertime 30
    punch(Date.new(2026, 4, 8), "08:00", "19:00") # 2h overtime
    punch(Date.new(2026, 4, 9), "08:00", "17:00") # regular holiday

    breakdown = PayrollBreakdown.new(generate(Date.new(2026, 4, 5), Date.new(2026, 4, 9)))

    assert_equal 5, breakdown.rows.size
    assert breakdown.reconciles?,
           "rows total #{breakdown.total} vs payroll #{breakdown.payroll_day_earnings}"
  end

  test "an incomplete day appears as a row but contributes nothing" do
    punch(Date.new(2026, 4, 6), "08:00", "17:00")
    punch(Date.new(2026, 4, 7), "08:00", nil)

    breakdown = PayrollBreakdown.new(generate(Date.new(2026, 4, 6), Date.new(2026, 4, 7)))
    incomplete = breakdown.rows.find(&:incomplete?)

    assert_not_nil incomplete, "the gap must be visible, not hidden"
    assert_equal 0.0, incomplete.total
    assert_equal "Incomplete", incomplete.day_type
    assert breakdown.reconciles?
  end

  test "a day is priced at its own scheduled hours" do
    # An 11-paid-hour roster: the day still pays exactly one daily rate.
    @employee.update!(shift_start: "06:00:00", shift_end: "18:00:00")
    date = Date.new(2026, 4, 6)
    punch(date, "06:00", "18:00")

    row = PayrollBreakdown.new(generate(date, date)).rows.first

    assert_equal 660, row.worked_minutes
    assert_in_delta 42.73, row.hourly_rate, 0.01, "470 over 11 paid hours"
    assert_equal 470.0, row.total
  end

  test "tardiness is included in the day's pay, matching the whole-salary gross" do
    date = Date.new(2026, 4, 6)
    punch(date, "08:30", "16:30") # 30 late + 30 undertime

    row = PayrollBreakdown.new(generate(date, date)).rows.first

    assert_equal 30, row.late_minutes
    assert_equal 30, row.undertime_minutes
    assert_in_delta 58.75, row.restored_pay, 0.02, "60 minutes at 470/8/60"
    assert_in_delta 470.0, row.total, 0.02, "gross shows the whole scheduled day"
  end

  test "it reports a mismatch when the time records changed after generation" do
    date = Date.new(2026, 4, 6)
    record = punch(date, "08:00", "17:00")
    payroll = generate(date, date)

    # Correct the punch without re-generating — the payroll is now stale.
    # The change has to be one that actually moves the money: shortening a day
    # does NOT, because late/undertime is restored into gross and deducted again,
    # so a half day still grosses a whole one. Overtime is a real change.
    record.update!(clock_out: Time.zone.parse("#{date} 19:00"))

    breakdown = PayrollBreakdown.new(payroll.reload)

    assert_not breakdown.reconciles?, "a stale payroll must be surfaced, not silently displayed"
    assert_operator breakdown.difference.abs, :>, 0.05
  end
end
