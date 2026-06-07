require "test_helper"

class ThirteenthMonthCalculatorTest < ActiveSupport::TestCase
  # Use a dedicated employee so payroll fixtures don't skew the YTD totals.
  setup do
    @employee = Employee.create!(name: "13th Test", person_id: "T13M001", basic_rate: 500)
  end

  def payroll(start_d, basic)
    Payroll.create!(employee: @employee, start_date: start_d, end_date: start_d + 14.days,
                    basic_pay: basic, gross_pay: basic, net_pay: basic, status: "processed")
  end

  test "13th month is total basic for the year divided by 12" do
    payroll(Date.new(2026, 1, 1), 6_000)
    payroll(Date.new(2026, 2, 1), 6_000)
    # 12,000 total basic / 12 = 1,000
    result = ThirteenthMonthCalculator.for(@employee, 2026)
    assert_equal 12_000.0, result[:ytd_basic]
    assert_equal 1_000.0, result[:thirteenth_month]
  end

  test "only counts payrolls within the given year" do
    payroll(Date.new(2026, 6, 1), 12_000)
    payroll(Date.new(2025, 6, 1), 99_000) # different year, ignored

    result = ThirteenthMonthCalculator.for(@employee, 2026)
    assert_equal 12_000.0, result[:ytd_basic]
    assert_equal 1_000.0, result[:thirteenth_month]
  end

  test "zero when no payrolls in the year" do
    result = ThirteenthMonthCalculator.for(@employee, 2099)
    assert_equal 0.0, result[:ytd_basic]
    assert_equal 0.0, result[:thirteenth_month]
  end
end
