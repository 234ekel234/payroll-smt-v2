require "test_helper"

class ExcelPayrollGeneratorTest < ActiveSupport::TestCase
  test "writes gross pay as a peso string with two decimals" do
    emp = Employee.create!(name: "Slip One", person_id: "SLIP1", company: "Solo Co",
                           basic_rate: 500, status_of_employment: "Regular")
    payroll = Payroll.create!(employee: emp, start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 15),
                              daily_rate: 500, days_worked: 10, gross_pay: 1000.5, net_pay: 1000.5,
                              total_deductions: 0, status: "draft")

    sheet = ExcelPayrollGenerator.new([ payroll ], "Solo Co").generate[0]

    # Gross pay lives at r+12 (after the reimbursement row).
    assert_equal "₱1,000.50", sheet[12][1].value
  end
end
