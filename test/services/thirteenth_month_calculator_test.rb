require "test_helper"

class ThirteenthMonthCalculatorTest < ActiveSupport::TestCase
  # Use a dedicated employee so payroll fixtures don't skew the totals.
  setup do
    @employee = Employee.create!(name: "13th Test", person_id: "T13M001", basic_rate: 500)
  end

  def payroll(start_d, basic)
    Payroll.create!(employee: @employee, start_date: start_d, end_date: start_d + 14.days,
                    basic_pay: basic, gross_pay: basic, net_pay: basic, status: "processed")
  end

  # --- Annual ---

  test "13th month is total basic for the year divided by 12" do
    payroll(Date.new(2026, 1, 1), 6_000)
    payroll(Date.new(2026, 2, 1), 6_000)
    # 12,000 total basic / 12 = 1,000
    result = ThirteenthMonthCalculator.for(@employee, 2026)
    assert_equal 12_000.0, result[:basic]
    assert_equal 1_000.0, result[:thirteenth_month]
  end

  test "only counts payrolls within the given year" do
    payroll(Date.new(2026, 6, 1), 12_000)
    payroll(Date.new(2025, 6, 1), 99_000) # different year, ignored

    result = ThirteenthMonthCalculator.for(@employee, 2026)
    assert_equal 12_000.0, result[:basic]
    assert_equal 1_000.0, result[:thirteenth_month]
  end

  test "zero when no payrolls in the year" do
    result = ThirteenthMonthCalculator.for(@employee, 2099)
    assert_equal 0.0, result[:basic]
    assert_equal 0.0, result[:thirteenth_month]
  end

  # --- Quarterly ---

  test "quarterly 13th month is the quarter's basic / 12, NOT / 3" do
    payroll(Date.new(2026, 1, 1), 10_000)
    payroll(Date.new(2026, 2, 1), 10_000)
    payroll(Date.new(2026, 3, 1), 10_000)

    q1 = ThirteenthMonthCalculator.for_quarter(@employee, 2026, 1)
    assert_equal 30_000.0, q1[:basic]
    assert_equal 2_500.0, q1[:thirteenth_month] # 30k / 12 — ÷3 would wrongly give 10k
  end

  test "quarter boundaries are respected" do
    payroll(Date.new(2026, 3, 31), 5_000) # last day of Q1
    payroll(Date.new(2026, 4, 1), 7_000)  # first day of Q2

    assert_equal 5_000.0, ThirteenthMonthCalculator.for_quarter(@employee, 2026, 1)[:basic]
    assert_equal 7_000.0, ThirteenthMonthCalculator.for_quarter(@employee, 2026, 2)[:basic]
  end

  test "the four quarters sum exactly to the annual figure" do
    (1..12).each { |m| payroll(Date.new(2026, m, 1), 10_000) }

    quarterly_total = (1..4).sum do |q|
      ThirteenthMonthCalculator.for_quarter(@employee, 2026, q)[:thirteenth_month]
    end
    annual = ThirteenthMonthCalculator.for(@employee, 2026)[:thirteenth_month]

    assert_equal annual, quarterly_total
    assert_equal 10_000.0, annual
  end
end
