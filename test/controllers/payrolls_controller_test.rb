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

  # --- Payslip breakdown: hours AND equivalent days ---
  # A "day" is the record's own scheduled paid hours, so a full shift reads as
  # 1 day whether the roster is 8 hours or 11 — the same basis payroll priced it
  # at. Converting against a flat 8 would report an 11-hour roster's ordinary day
  # as 1.38 days.

  def payroll_for_roster(person_id:, shift_start:, shift_end:, punches:)
    employee = Employee.create!(
      name: person_id, person_id: person_id, basic_rate: 800.0, allowance_per_day: 0.0,
      shift_start: shift_start, shift_end: shift_end,
      break_start: "12:00:00", break_end: "13:00:00",
      work_days: Date::DAYNAMES, active: true,
      apply_sss: false, apply_phic: false, apply_hdmf: false
    )
    punches.each do |date, clock_in, clock_out|
      DailyTimeRecord.create!(
        employee: employee, date: date,
        clock_in:  Time.zone.parse("#{date} #{clock_in}"),
        clock_out: Time.zone.parse("#{date} #{clock_out}")
      )
    end
    from, to = punches.map(&:first).minmax
    PayrollGenerator.new(start_date: from, end_date: to, employees: [ employee ]).generate!
    Payroll.find_by(employee: employee, start_date: from)
  end

  test "the breakdown reports a full ordinary day as one day on an 8-hour roster" do
    payroll = payroll_for_roster(
      person_id: "TBD-8", shift_start: "08:00:00", shift_end: "17:00:00",
      punches: [ [ Date.new(2026, 4, 6), "08:00", "17:00" ] ]
    )

    get payroll_url(payroll)
    assert_response :success
    assert_equal 1.0, assigns_slice_reg_days
    assert_match "1 day", response.body
  end

  test "a full ordinary day on an 11-hour roster is also one day, not 1.38" do
    payroll = payroll_for_roster(
      person_id: "TBD-11", shift_start: "06:00:00", shift_end: "18:00:00",
      punches: [ [ Date.new(2026, 4, 6), "06:00", "18:00" ] ]
    )

    get payroll_url(payroll)
    assert_response :success
    assert_equal 1.0, assigns_slice_reg_days, "660 paid minutes is one full day on an 11-hour roster"
  end

  test "partial days and overtime are reported as fractional days" do
    payroll = payroll_for_roster(
      person_id: "TBD-OT", shift_start: "08:00:00", shift_end: "17:00:00",
      punches: [ [ Date.new(2026, 4, 6), "08:00", "19:00" ] ] # full day + 2h OT
    )

    get payroll_url(payroll)
    assert_response :success
    assert_equal 1.0,  assigns_slice_reg_days
    assert_equal 0.25, @controller.instance_variable_get(:@slice_ot_days), "2 hours of an 8-hour day"
  end

  test "worked and forfeited days reconcile to the whole scheduled day" do
    payroll = payroll_for_roster(
      person_id: "TBD-HALF", shift_start: "08:00:00", shift_end: "17:00:00",
      punches: [ [ Date.new(2026, 4, 6), "08:00", "12:00" ] ] # half a day
    )

    get payroll_url(payroll)
    assert_response :success
    worked = assigns_slice_reg_days
    tardy  = @controller.instance_variable_get(:@tardy_days)
    assert_equal 0.5, worked
    assert_equal 0.5, tardy
    assert_equal 1.0, worked + tardy, "worked + forfeited must account for the whole day"
  end

  def assigns_slice_reg_days
    @controller.instance_variable_get(:@slice_reg_days)
  end
end
