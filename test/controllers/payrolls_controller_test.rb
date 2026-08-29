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

  # --- Late, undertime and overtime must agree with what was computed ---
  # The tiles are what the employee reads. If they disagree with the DTR columns
  # or with the "Late / UT" deduction, the payslip cannot be reconciled.

  def ivar(name) = @controller.instance_variable_get(name)

  def payroll_for_day(person_id:, date:, clock_in:, clock_out:, work_days: Date::DAYNAMES)
    employee = Employee.create!(
      name: person_id, person_id: person_id, basic_rate: 800.0, allowance_per_day: 0.0,
      shift_start: "08:00:00", shift_end: "17:00:00",
      break_start: "12:00:00", break_end: "13:00:00",
      work_days: work_days, active: true,
      apply_sss: false, apply_phic: false, apply_hdmf: false
    )
    DailyTimeRecord.create!(
      employee: employee, date: date,
      clock_in:  Time.zone.parse("#{date} #{clock_in}"),
      clock_out: Time.zone.parse("#{date} #{clock_out}")
    )
    PayrollGenerator.new(start_date: date, end_date: date, employees: [ employee ]).generate!
    Payroll.find_by(employee: employee, start_date: date)
  end

  test "the late and undertime tiles match the Late / UT deduction exactly" do
    # 20 min late + 20 min early out on an 8-hour day at 800.00 => 40 min at 1.6667
    payroll = payroll_for_day(person_id: "TLU-1", date: Date.new(2026, 4, 6),
                              clock_in: "08:20", clock_out: "16:40")

    get payroll_url(payroll)
    assert_response :success

    assert_equal 20, ivar(:@late_mins)
    assert_equal 20, ivar(:@ut_mins)
    assert_equal 0,  ivar(:@forgiven_mins)
    assert_in_delta 66.67, payroll.late_ut_amount, 0.01
    # What the tile shows must be what the deduction charges.
    assert_in_delta payroll.late_ut_amount,
                    (ivar(:@late_mins) + ivar(:@ut_mins) - ivar(:@forgiven_mins)) * 800.0 / 8 / 60, 0.01
  end

  test "lateness inside the grace is shown in full but charged nothing" do
    payroll = payroll_for_day(person_id: "TLU-2", date: Date.new(2026, 4, 6),
                              clock_in: "08:03", clock_out: "17:00")

    get payroll_url(payroll)
    assert_response :success

    assert_equal 3, ivar(:@late_mins),     "the true lateness is reported, not hidden"
    assert_equal 3, ivar(:@forgiven_mins), "and marked as forgiven"
    assert_equal 0.0, payroll.late_ut_amount
    assert_equal 800.0, payroll.gross_pay.to_f, "paid the whole day"
  end

  test "late and undertime are not counted on a rest day" do
    payroll = payroll_for_day(person_id: "TLU-3", date: Date.new(2026, 4, 5), # a Sunday
                              clock_in: "09:00", clock_out: "16:00",
                              work_days: Date::DAYNAMES[1..6])

    get payroll_url(payroll)
    assert_response :success

    assert_equal 0, ivar(:@late_mins)
    assert_equal 0, ivar(:@ut_mins)
    assert_equal 0.0, payroll.late_ut_amount
  end

  test "the overtime tile reports ordinary-day overtime" do
    payroll = payroll_for_day(person_id: "TOT-1", date: Date.new(2026, 4, 6),
                              clock_in: "08:00", clock_out: "19:00")

    get payroll_url(payroll)
    assert_response :success

    assert_equal 120, ivar(:@slice_ot_mins)
    assert_equal 0,   ivar(:@slice_ot_premium_mins)
    assert_operator payroll.overtime_pay.to_f, :>, 0
  end

  test "overtime on a rest day is still reported as overtime" do
    # It used to show 0h 00m: the tile excluded premium days, so an employee who
    # had just worked two hours of overtime was told they worked none.
    payroll = payroll_for_day(person_id: "TOT-2", date: Date.new(2026, 4, 5), # a Sunday
                              clock_in: "08:00", clock_out: "19:00",
                              work_days: Date::DAYNAMES[1..6])

    get payroll_url(payroll)
    assert_response :success

    assert_equal 120, ivar(:@slice_ot_mins), "two hours of rest-day overtime"
    assert_equal 120, ivar(:@slice_ot_premium_mins), "all of it at premium rates"
    # The premium is paid inside the rest-day bucket, which is why the tile says so.
    assert_equal 0.0, payroll.overtime_pay.to_f
    assert_operator payroll.rest_day_pay.to_f, :>, 0
  end

  test "the overtime tile always agrees with the time record" do
    [ [ "TOT-A", Date.new(2026, 4, 6), Date::DAYNAMES ],        # ordinary day
      [ "TOT-B", Date.new(2026, 4, 5), Date::DAYNAMES[1..6] ] # rest day
    ].each do |person_id, date, work_days|
      payroll = payroll_for_day(person_id: person_id, date: date,
                                clock_in: "08:00", clock_out: "19:00", work_days: work_days)
      get payroll_url(payroll)

      assert_equal payroll.daily_time_records.sum(:overtime_minutes), ivar(:@slice_ot_mins),
                   "#{person_id}: the tile and the time record disagree on overtime"
    end
  end

  # --- ATTENDANCE BREAKDOWN ON THE PAYSLIP ---

  def payroll_with_override
    employee = Employee.create!(
      name: "Breakdown View", person_id: "TBV-1", basic_rate: 800.0, allowance_per_day: 0.0,
      shift_start: "08:00:00", shift_end: "17:00:00",
      break_start: "12:00:00", break_end: "13:00:00", work_days: Date::DAYNAMES,
      apply_sss: false, apply_phic: false, apply_hdmf: false
    )
    first = Date.new(2026, 4, 6)
    DailyTimeRecord.create!(
      employee: employee, date: first,
      clock_in: Time.zone.parse("#{first} 08:00"), clock_out: Time.zone.parse("#{first} 17:00")
    )
    DailyTimeRecord.create!(
      employee: employee, date: first + 1,
      clock_in: Time.zone.parse("#{first + 1} 08:00"), clock_out: Time.zone.parse("#{first + 1} 12:00")
    ).update!(override_regular_minutes: 480, override_overtime_minutes: 60, override_reason: "approved OT")

    PayrollGenerator.new(start_date: first, end_date: first + 1, employees: [ employee ]).generate!
    Payroll.find_by(employee: employee, start_date: first)
  end

  test "the payslip renders a per-day attendance breakdown" do
    payroll = payroll_with_override

    get payroll_url(payroll)

    assert_response :success
    assert_select "table" do
      assert_select "th", text: /Day Pay/
    end
    assert_match "Attendance", response.body
    breakdown = @controller.instance_variable_get(:@breakdown)
    assert_equal 2, breakdown.rows.size
    assert breakdown.reconciles?, "the rows must add up to the payroll"
  end

  test "an overridden day is marked on the payslip with its reason" do
    payroll = payroll_with_override

    get payroll_url(payroll)

    assert_response :success
    assert_match "Manual override", response.body
    assert_match "approved OT", response.body
  end

  test "staff see the override control and viewers do not" do
    payroll = payroll_with_override

    get payroll_url(payroll)
    assert_match "override-", response.body, "staff get the inline editor"

    sign_in_as(users(:two)) # viewer
    get payroll_url(payroll)
    assert_response :success
    assert_no_match(/Override this day/, response.body, "viewers get the breakdown but no controls")
  end

  # --- SINGLE-PAYROLL RE-GENERATION ---
  # Generation REPLACES the record, so the id changes and only drafts are eligible.

  test "re-generating replaces the payroll and redirects to the new record" do
    payroll = payroll_with_override
    original_id = payroll.id

    post regenerate_payroll_path(payroll)

    fresh = Payroll.find_by(employee: payroll.employee, start_date: payroll.start_date)
    assert_not_nil fresh
    assert_not_equal original_id, fresh.id, "generation replaces rather than updates"
    assert_redirected_to fresh
    assert_nil Payroll.find_by(id: original_id), "the old draft is gone, not left beside the new one"
  end

  test "re-generating applies a manual override entered since the last run" do
    payroll = payroll_with_override
    record = payroll.daily_time_records.order(:date).last
    record.update!(override_amount: 1234, override_reason: "approved")

    post regenerate_payroll_path(payroll)
    fresh = Payroll.find_by(employee: payroll.employee, start_date: payroll.start_date)

    assert_equal 2034.0, fresh.gross_pay.to_f, "800 computed + 1234 overridden"
  end

  test "re-generating is refused for a payroll that is not a draft" do
    payroll = payroll_with_override
    payroll.update_columns(status: "processed")

    post regenerate_payroll_path(payroll)

    assert_redirected_to payroll
    assert_match(/only draft/i, flash[:alert].to_s)
    assert_not_nil Payroll.find_by(id: payroll.id), "the processed payroll is untouched"
    assert_equal 1, Payroll.where(employee: payroll.employee, start_date: payroll.start_date).count,
                 "and no duplicate was created beside it"
  end

  test "a viewer cannot re-generate" do
    payroll = payroll_with_override
    sign_in_as(users(:two)) # viewer

    post regenerate_payroll_path(payroll)

    assert_response :redirect
    assert_not_nil Payroll.find_by(id: payroll.id), "the draft is untouched"
  end

  test "the printed payslip carries no interactive override controls" do
    payroll = payroll_with_override

    get payroll_url(payroll)
    assert_response :success

    body = response.body
    breakdown = body[/Attendance &amp; Computation.*?<\/table>/m]
    assert_not_nil breakdown, "the breakdown section must render"

    # The payslip is also rendered to PDF via this same template, so every
    # interactive control has to be excluded from print — a payslip handed to an
    # employee must not carry edit affordances.
    breakdown.scan(/<(form|input|button)[^>]*>/).each do
      control = Regexp.last_match(0)
      assert_match(/d-print-none/, control,
                   "interactive control is not hidden in print: #{control[0, 120]}")
    end
  end
end
