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
    # Net pay (r+25) is also a peso string with two decimals.
    assert_equal "₱1,000.50", sheet[25][1].value
  end

  test "printed gross includes reimbursements so the slip reconciles" do
    emp = Employee.create!(name: "Slip Two", person_id: "SLIP2", company: "Solo Co",
                           basic_rate: 500, status_of_employment: "Regular")
    payroll = Payroll.create!(employee: emp, start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 15),
                              daily_rate: 500, days_worked: 10, gross_pay: 1000, net_pay: 1150,
                              total_deductions: 0, status: "draft")
    payroll.payroll_deductions.create!(category: :reimbursement, label: "Transport", amount: 150, note: "Reimbursement")

    sheet = ExcelPayrollGenerator.new([ payroll ], "Solo Co").generate[0]

    assert_equal 150.0, sheet[11][1].value                # reimbursement line
    assert_equal "₱1,150.00", sheet[12][1].value          # printed gross = 1000 + 150
  end

  test "fills the net pay cell with the company brand color" do
    Company.find_or_create_by!(name: "Brandy Co").update!(brand_color: "#c0392b")
    emp = Employee.create!(name: "Slip Three", person_id: "SLIP3", company: "Brandy Co",
                           basic_rate: 500, status_of_employment: "Regular")
    payroll = Payroll.create!(employee: emp, start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 15),
                              daily_rate: 500, days_worked: 10, gross_pay: 1000, net_pay: 1000,
                              total_deductions: 0, status: "draft")

    sheet = ExcelPayrollGenerator.new([ payroll ], "Brandy Co").generate[0]

    # The whole header row and the whole NET PAY row (label + value cells) are
    # filled with the brand color (header text color is left untouched).
    assert_equal "C0392B", sheet[0][0].fill_color.upcase
    assert_equal "C0392B", sheet[0][1].fill_color.upcase
    assert_equal "C0392B", sheet[25][0].fill_color.upcase
    assert_equal "C0392B", sheet[25][1].fill_color.upcase
  end

  test "falls back to the app default color when the company has none" do
    emp = Employee.create!(name: "Slip Four", person_id: "SLIP4", company: "Plain Co",
                           basic_rate: 500, status_of_employment: "Regular")
    payroll = Payroll.create!(employee: emp, start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 15),
                              daily_rate: 500, days_worked: 10, gross_pay: 1000, net_pay: 1000,
                              total_deductions: 0, status: "draft")

    sheet = ExcelPayrollGenerator.new([ payroll ], "Plain Co").generate[0]

    assert_equal Company::DEFAULT_BRAND_COLOR.delete("#").upcase, sheet[25][1].fill_color.upcase
  end
end
