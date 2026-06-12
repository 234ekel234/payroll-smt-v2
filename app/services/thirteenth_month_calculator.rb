# Computes 13th month pay (Philippines): total BASIC salary earned in a period
# divided by 12. Basic excludes allowances, overtime, holiday/rest premiums, and
# night differential — which matches the Payroll#basic_pay column.
#
# The divisor is always 12 by law (PD 851), regardless of payout frequency.
# A quarterly release is just the standard 13th month sliced by quarter: each
# quarter pays (that quarter's basic) / 12, so the four quarters sum exactly to
# the annual figure. Do NOT divide by the number of months in the period.
class ThirteenthMonthCalculator
  DIVISOR = 12.0

  # First and last month number for each quarter.
  QUARTERS = { 1 => [ 1, 3 ], 2 => [ 4, 6 ], 3 => [ 7, 9 ], 4 => [ 10, 12 ] }.freeze

  # Full calendar year.
  def self.for(employee, year)
    for_range(employee, Date.new(year, 1, 1), Date.new(year, 12, 31))
  end

  # One quarter (1–4) of the given year.
  def self.for_quarter(employee, year, quarter)
    first_month, last_month = QUARTERS.fetch(quarter)
    start_date = Date.new(year, first_month, 1)
    end_date   = Date.new(year, last_month, 1).end_of_month
    for_range(employee, start_date, end_date)
  end

  # Core computation over an arbitrary date range.
  def self.for_range(employee, start_date, end_date)
    basic = employee.payrolls.where(start_date: start_date..end_date).sum(:basic_pay).to_f
    {
      basic: basic.round(2),
      thirteenth_month: (basic / DIVISOR).round(2)
    }
  end
end
