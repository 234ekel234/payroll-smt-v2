require "test_helper"

class PayrollsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:one))
    @payroll = payrolls(:one)
  end

  test "should get index" do
    get payrolls_url
    assert_response :success
  end

  # --- Filter persistence ---

  test "index remembers filters and re-applies them on a bare visit" do
    get payrolls_url(start_date: "2026-01-01", end_date: "2026-01-31",
                     companies: [ "SMT" ], payment_method: "cash")
    assert_response :success
    assert_equal "cash", session[:payroll_filters]["payment_method"]
    assert_equal [ "SMT" ], session[:payroll_filters]["companies"]

    # A visit with no filters at all — the navbar link, or the redirect after
    # generate/delete — restores the remembered set instead of resetting.
    get payrolls_url
    assert_response :success
    assert_match "SMT", response.body
    assert_equal "2026-01-01", session[:payroll_filters]["start_date"]
  end

  test "removing a filter is remembered as removed, not restored" do
    get payrolls_url(start_date: "2026-01-01", end_date: "2026-01-31",
                     companies: [ "SMT" ], payment_method: "cash")
    assert_equal "cash", session[:payroll_filters]["payment_method"]

    # What "Clear all" and the filter chips link to: dates present, others dropped.
    get payrolls_url(start_date: "2026-01-01", end_date: "2026-01-31")
    assert_nil session[:payroll_filters]["payment_method"]
    assert_nil session[:payroll_filters]["companies"]
  end

  test "bulk-select ids are not remembered as a filter" do
    get payrolls_url(start_date: "2026-01-01", end_date: "2026-01-31",
                     payroll_ids: [ @payroll.id ])

    assert_not session[:payroll_filters].key?("payroll_ids")
  end

  test "should get new" do
    get new_payroll_url
    assert_response :success
  end

  test "should create payroll" do
    assert_difference("Payroll.count") do
      post payrolls_url, params: { payroll: { allowance: @payroll.allowance, basic_pay: @payroll.basic_pay, daily_rate: @payroll.daily_rate, days_worked: @payroll.days_worked, employee_id: @payroll.employee_id, end_date: @payroll.end_date, gross_pay: @payroll.gross_pay, holiday_pay: @payroll.holiday_pay, net_pay: @payroll.net_pay, night_diff_pay: @payroll.night_diff_pay, overtime_pay: @payroll.overtime_pay, processed_at: @payroll.processed_at, rest_day_pay: @payroll.rest_day_pay, start_date: @payroll.start_date, status: @payroll.status, total_deductions: @payroll.total_deductions } }
    end

    assert_redirected_to payroll_url(Payroll.last)
  end

  test "should show payroll" do
    get payroll_url(@payroll)
    assert_response :success
  end

  test "should get edit" do
    get edit_payroll_url(@payroll)
    assert_response :success
  end

  test "should update payroll" do
    patch payroll_url(@payroll), params: { payroll: { allowance: @payroll.allowance, basic_pay: @payroll.basic_pay, daily_rate: @payroll.daily_rate, days_worked: @payroll.days_worked, employee_id: @payroll.employee_id, end_date: @payroll.end_date, gross_pay: @payroll.gross_pay, holiday_pay: @payroll.holiday_pay, net_pay: @payroll.net_pay, night_diff_pay: @payroll.night_diff_pay, overtime_pay: @payroll.overtime_pay, processed_at: @payroll.processed_at, rest_day_pay: @payroll.rest_day_pay, start_date: @payroll.start_date, status: @payroll.status, total_deductions: @payroll.total_deductions } }
    assert_redirected_to payroll_url(@payroll)
  end

  test "update adds reimbursements that increase net pay" do
    @payroll.update!(gross_pay: 1000)
    @payroll.payroll_deductions.destroy_all

    patch payroll_url(@payroll), params: { payroll: {
      gross_pay: 1000,
      reimbursements: [ { description: "Transport", amount: "150" }, { description: "", amount: "0" } ]
    } }

    @payroll.reload
    assert_equal 150.0, @payroll.total_reimbursements
    assert_equal [ "Transport" ], @payroll.reimbursement_line_items.map(&:label)
    assert_equal 1150.0, @payroll.net_pay.to_f # 1000 - 0 deductions + 150
  end

  test "should destroy payroll" do
    assert_difference("Payroll.count", -1) do
      delete payroll_url(@payroll)
    end

    assert_redirected_to payrolls_url
  end
end
