require "test_helper"

class ReportsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:one)) }

  test "should get attendance calendar" do
    get attendance_report_url
    assert_response :success
  end

  test "attendance calendar renders for a specific employee and month" do
    emp = employees(:one)
    emp.daily_time_records.create!(date: Date.new(2026, 5, 4),
                                   clock_in: Time.zone.local(2026, 5, 4, 8, 0),
                                   clock_out: Time.zone.local(2026, 5, 4, 17, 0))
    get attendance_report_url(employee_id: emp.id, month: "2026-05")
    assert_response :success
    assert_match "Attendance Calendar", response.body
    assert_match emp.name, response.body
  end

  test "attendance calendar tolerates an invalid month param" do
    get attendance_report_url(month: "not-a-month")
    assert_response :success
  end

  test "should get 13th month report" do
    get thirteenth_month_report_url(year: 2026)
    assert_response :success
    assert_match "13th Month Pay — 2026", response.body
  end

  test "13th month report groups employees by company with subtotals" do
    get thirteenth_month_report_url(year: 2026)
    assert_response :success
    assert_match "Subtotal", response.body
    assert_match employees(:one).company.to_s, response.body
  end

  test "13th month report renders a quarterly view" do
    get thirteenth_month_report_url(year: 2026, quarter: 2)
    assert_response :success
    assert_match "Q2 2026", response.body
    assert_match "Quarterly release", response.body
  end

  test "13th month report ignores an out-of-range quarter and falls back to full year" do
    get thirteenth_month_report_url(year: 2026, quarter: 9)
    assert_response :success
    assert_match "13th Month Pay — 2026", response.body
  end

  test "should get remittance report" do
    get remittance_report_url(month: "2026-05")
    assert_response :success
    assert_match "Statutory Remittance", response.body
  end

  test "remittance report tolerates an invalid month param" do
    get remittance_report_url(month: "not-a-month")
    assert_response :success
  end

  test "remittance report lists an employee's statutory contributions" do
    emp = employees(:one)
    payroll = emp.payrolls.create!(
      start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 15),
      gross_pay: 10_000, net_pay: 10_000, status: "draft"
    )
    payroll.payroll_deductions.create!(category: :statutory, label: "SSS", note: "SSS", amount: 450)
    payroll.payroll_deductions.create!(category: :statutory, label: "PHIC", note: "PHIC", amount: 250)

    get remittance_report_url(month: "2026-05")
    assert_response :success
    assert_match emp.name, response.body
  end

  test "remittance report exports xlsx" do
    get remittance_report_url(month: "2026-05", format: :xlsx)
    assert_response :success
    assert_equal "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                 response.media_type
  end
end
