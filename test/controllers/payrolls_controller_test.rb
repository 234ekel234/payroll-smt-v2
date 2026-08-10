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

  # --- Pagination ---
  # The table is paginated, but the stat tiles describe the whole filtered period
  # and the summary workbook is the whole period by definition. Both must keep
  # reading the full scope, not the page.

  def create_payrolls(count, start_date:, end_date:)
    employee = Employee.create!(name: "Paginated", person_id: "TPAG", basic_rate: 500)
    count.times do |i|
      Payroll.create!(employee: employee, start_date: start_date, end_date: end_date,
                      gross_pay: 100, total_deductions: 10, net_pay: 90,
                      daily_rate: 500, days_worked: 1, status: "draft")
    end
  end

  test "index paginates the table" do
    create_payrolls(PayrollsController::PER_PAGE + 5, start_date: "2027-02-01", end_date: "2027-02-28")

    get payrolls_url(start_date: "2027-02-01", end_date: "2027-02-28")
    assert_response :success
    assert_select "tbody tr", count: PayrollsController::PER_PAGE
    assert_match "page=2", response.body, "expected a link to the next page"
  end

  test "the second page returns the remaining rows" do
    create_payrolls(PayrollsController::PER_PAGE + 5, start_date: "2027-04-01", end_date: "2027-04-30")

    get payrolls_url(start_date: "2027-04-01", end_date: "2027-04-30", page: 2)
    assert_response :success
    assert_select "tbody tr", count: 5
  end

  test "the period totals cover every page, not just the visible one" do
    total = PayrollsController::PER_PAGE + 5 # 30 payrolls of 100 gross / 90 net
    create_payrolls(total, start_date: "2027-03-01", end_date: "2027-03-31")

    get payrolls_url(start_date: "2027-03-01", end_date: "2027-03-31")
    assert_response :success

    # Summing the rendered rows instead would report only the 25 on this page.
    assert_match "₱3,000.00", response.body, "gross must not stop at the page boundary"
    assert_match "₱2,700.00", response.body, "net must not stop at the page boundary"
  end

  test "a single page of results renders no pagination footer" do
    create_payrolls(3, start_date: "2027-06-01", end_date: "2027-06-30")

    get payrolls_url(start_date: "2027-06-01", end_date: "2027-06-30")
    assert_response :success
    assert_no_match "page=2", response.body
  end

  test "the summary export is the whole period, so paging cannot change it" do
    create_payrolls(PayrollsController::PER_PAGE + 5, start_date: "2027-05-01", end_date: "2027-05-31")

    get payrolls_url(start_date: "2027-05-01", end_date: "2027-05-31", format: :xlsx)
    assert_response :success
    first_page = response.body

    # If the workbook were built from the paginated collection, asking for page 2
    # would produce a different (shorter) file.
    get payrolls_url(start_date: "2027-05-01", end_date: "2027-05-31", format: :xlsx, page: 2)
    assert_response :success
    assert_equal first_page.bytesize, response.body.bytesize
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
