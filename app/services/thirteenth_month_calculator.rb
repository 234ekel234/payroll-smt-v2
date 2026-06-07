# Computes 13th month pay (Philippines): total BASIC salary earned during the
# calendar year divided by 12. Basic excludes allowances, overtime, holiday/rest
# premiums, and night differential — which matches the Payroll#basic_pay column.
class ThirteenthMonthCalculator
  def self.for(employee, year)
    range = Date.new(year, 1, 1)..Date.new(year, 12, 31)
    ytd_basic = employee.payrolls.where(start_date: range).sum(:basic_pay).to_f
    {
      ytd_basic: ytd_basic.round(2),
      thirteenth_month: (ytd_basic / 12.0).round(2)
    }
  end
end
