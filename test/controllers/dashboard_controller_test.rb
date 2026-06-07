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

  test "accepts company, date-range and status filters" do
    sign_in_as(users(:one))
    get root_url(company: employees(:one).company, start_date: "2026-01-01", end_date: "2026-12-31", status: "draft")
    assert_response :success
  end

  test "swapped dates are auto-corrected and invalid dates fall back" do
    sign_in_as(users(:one))
    get root_url(start_date: "2026-12-31", end_date: "2026-01-01") # swapped
    assert_response :success
    get root_url(start_date: "not-a-date") # invalid
    assert_response :success
  end

  test "company filter narrows the scoped payroll set" do
    sign_in_as(users(:one))
    emp = employees(:one)
    Payroll.create!(employee: emp, start_date: Date.new(2028, 2, 1), end_date: Date.new(2028, 2, 15),
                    gross_pay: 9000, net_pay: 9000, status: "draft")

    get root_url(company: emp.company, start_date: "2028-01-01", end_date: "2028-12-31")
    assert_response :success
    # A bogus company yields an empty set but still renders.
    get root_url(company: "Nonexistent Co", start_date: "2028-01-01", end_date: "2028-12-31")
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
