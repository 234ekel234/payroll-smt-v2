require "test_helper"

class PayrollCalculatorTest < ActiveSupport::TestCase
  # The SSS contribution base is LAST MONTH'S ACTUAL GROSS. Periods here are
  # arbitrary and often short (every 3-5 days), so a month routinely holds several
  # payrolls — the base must be their sum, not any single one of them.
  #
  # A dedicated employee keeps the payroll fixtures out of the totals.
  setup do
    @employee = Employee.create!(name: "SSS Base Test", person_id: "TSSS001",
                                 basic_rate: 500, apply_sss: true)

    # The fixture only defines sss_low (0-5,249.99 -> 250). Without a second
    # bracket every base caps at the max bracket and the test proves nothing.
    GovDeductionBracket.create!(deduction_type: :sss, range_min: 5250, range_max: 30_000, amount: 900)

    @reference = Date.new(2026, 6, 1) # last month => May 2026
  end

  def payroll(start_d, gross)
    Payroll.create!(employee: @employee, start_date: start_d, end_date: start_d + 4.days,
                    gross_pay: gross, net_pay: gross, status: "processed")
  end

  def sss_for(reference = @reference)
    PayrollCalculator.calculate_all(@employee, reference, apply_sss: true)[:sss_ee]
  end

  test "SSS base sums every payroll in the previous month, not just the latest" do
    payroll(Date.new(2026, 5, 1),  4_000)
    payroll(Date.new(2026, 5, 16), 4_000)

    # Sum = 8,000 -> the 5,250-30,000 bracket -> 900.
    # Taking only the most recent payroll would see 4,000 -> the low bracket -> 250.
    assert_equal 900.0, sss_for
  end

  test "short periods aggregate to the correct bracket" do
    # Six 5-day runs of 1,500 each = 9,000 for the month.
    6.times { |i| payroll(Date.new(2026, 5, 1) + (i * 5).days, 1_500) }

    assert_equal 900.0, sss_for
  end

  test "a single payroll in the month still uses its own gross" do
    payroll(Date.new(2026, 5, 10), 4_000)

    assert_equal 250.0, sss_for # 4,000 -> low bracket
  end

  test "falls back to projected monthly when there is no history" do
    # No payrolls at all -> basic_rate 500 * 26 = 13,000 -> the high bracket.
    assert_equal 900.0, sss_for
  end

  test "only the previous month counts toward the base" do
    payroll(Date.new(2026, 5, 20), 1_000)  # in scope
    payroll(Date.new(2026, 4, 20), 90_000) # month before last, ignored
    payroll(Date.new(2026, 6, 20), 90_000) # the current month, ignored

    # 1,000 alone -> low bracket. If out-of-month payrolls leaked in it would cap high.
    assert_equal 250.0, sss_for
  end

  test "payrolls are attributed to the month they start in" do
    payroll(Date.new(2026, 5, 30), 8_000) # starts in May, ends in June

    assert_equal 900.0, sss_for
  end
end
