require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  test "root requires sign-in" do
    get root_url
    assert_redirected_to new_session_path
  end

  test "signed-in user sees the dashboard with company breakdown" do
    sign_in_as(users(:two)) # viewer
    get root_url
    assert_response :success
    assert_match "Dashboard", response.body
    assert_match "Company Breakdown", response.body
  end

  test "admin sees recent activity panel" do
    sign_in_as(users(:one))
    # generate at least one audited change
    employees(:one).update!(name: "Activity Source")
    get root_url
    assert_response :success
    assert_match "Recent Activity", response.body
  end

  test "non-admin does not see recent activity panel" do
    sign_in_as(users(:hr))
    get root_url
    assert_no_match "Recent Activity", response.body
  end

  test "year filter is accepted" do
    sign_in_as(users(:one))
    get root_url(year: 2025)
    assert_response :success
  end

  test "deductions breakdown by category reconciles with payroll totals" do
    sign_in_as(users(:one))
    payroll = Payroll.create!(employee: employees(:one), start_date: Date.new(2027, 3, 1),
                              end_date: Date.new(2027, 3, 15), gross_pay: 10_000, net_pay: 10_000, status: "draft")
    payroll.apply_amount_fields("sss_amount" => 600, "cash_advance" => 400)
    payroll.calculate_final_amounts!

    get root_url(year: 2027)
    assert_response :success
    assert_match "Deductions Breakdown", response.body

    range = Date.new(2027, 1, 1)..Date.new(2027, 12, 31)
    by_cat = PayrollDeduction.joins(:payroll).where(payrolls: { start_date: range }).sum(:amount).to_f
    by_col = Payroll.where(start_date: range).sum(:total_deductions).to_f
    assert_in_delta by_col, by_cat, 0.01
    assert_equal 1000.0, by_cat
  end
end
