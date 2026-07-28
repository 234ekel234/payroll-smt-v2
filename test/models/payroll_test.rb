require "test_helper"

class PayrollTest < ActiveSupport::TestCase
  def setup
    @payroll = payrolls(:one)
  end

  test "requires start_date" do
    @payroll.start_date = nil
    assert_not @payroll.valid?
  end

  test "requires end_date" do
    @payroll.end_date = nil
    assert_not @payroll.valid?
  end

  test "requires gross_pay" do
    @payroll.gross_pay = nil
    assert_not @payroll.valid?
  end

  test "total_statutory sums sss, phic, and hdmf" do
    # Phase 5: statutory amounts live in line items, set via apply_amount_fields.
    @payroll.apply_amount_fields(
      "sss_amount" => 581.30, "phic_amount" => 450.00, "hdmf_amount" => 200.00
    )
    assert_in_delta 1231.30, @payroll.total_statutory, 0.01
  end

  test "calculate_final_amounts sets net_pay to gross minus deductions" do
    @payroll.update!(gross_pay: 15_000.00)
    @payroll.apply_amount_fields(
      "sss_amount" => 581.30, "phic_amount" => 450.00, "hdmf_amount" => 200.00
    )

    @payroll.calculate_final_amounts!
    @payroll.reload

    assert_in_delta 1231.30, @payroll.total_deductions, 0.01
    assert_in_delta 13_768.70, @payroll.net_pay, 0.01
  end

  test "net_pay floors at zero" do
    @payroll.update!(gross_pay: 100.00)
    @payroll.apply_amount_fields("sss_amount" => 500.00)

    @payroll.calculate_final_amounts!
    @payroll.reload

    assert_equal 0.0, @payroll.net_pay.to_f
  end

  # --- Tardiness (display-only) ---

  test "late_pay_equivalent uses the 8h/day per-minute basis" do
    payroll = Payroll.new(daily_rate: 480) # ₱480 / 8h / 60m = ₱1.00 per minute
    assert_equal 30.0, payroll.late_pay_equivalent(30)
    assert_equal 0.0,  payroll.late_pay_equivalent(0)
  end

  test "tardiness totals sum late and undertime across the period's DTRs" do
    payroll = payrolls(:one)
    dtr = payroll.employee.daily_time_records.create!(
      date: payroll.start_date, clock_in: "2026-01-08 08:00", clock_out: "2026-01-08 17:00"
    )
    # bypass the slicer recompute for deterministic values
    dtr.update_columns(late_minutes: 25, undertime_minutes: 15)
    payroll.reload

    assert_equal 25, payroll.late_minutes_total
    assert_equal 15, payroll.undertime_minutes_total
    assert_equal 40, payroll.tardy_minutes_total
    # late_pay_equivalent defaults to the combined figure behind the Late / UT line
    assert_equal payroll.late_pay_equivalent(40), payroll.late_pay_equivalent
  end

  # --- Late as an explicit, net-neutral deduction ---

  test "apply_late_ut_deduction posts a Late / UT adjustment line" do
    @payroll.update!(gross_pay: 500.00)
    @payroll.payroll_deductions.destroy_all
    @payroll.apply_late_ut_deduction(20.00)

    line = @payroll.payroll_deductions.find_by(label: "Late / UT")
    assert_not_nil line
    assert_equal "adjustment", line.category
    assert_in_delta 20.00, line.amount, 0.01

    @payroll.calculate_final_amounts!
    assert_in_delta 480.00, @payroll.reload.net_pay, 0.01
  end

  test "apply_late_ut_deduction skips a zero or negative amount" do
    @payroll.payroll_deductions.destroy_all
    @payroll.apply_late_ut_deduction(0)
    @payroll.apply_late_ut_deduction(-5)
    assert_nil @payroll.payroll_deductions.find_by(label: "Late / UT")
  end

  test "Late / UT line survives an edit-save via the late_ut_amount field" do
    @payroll.update!(gross_pay: 500.00)
    @payroll.payroll_deductions.destroy_all
    @payroll.apply_late_ut_deduction(20.00)

    # The edit path rebuilds column-backed categories (incl. :adjustment) from the
    # form's amount fields; the prefilled late_ut_amount keeps the line intact.
    @payroll.apply_amount_fields("late_ut_amount" => @payroll.late_ut_amount)
    @payroll.payroll_deductions.reload

    assert_in_delta 20.00, @payroll.late_ut_amount, 0.01
    assert_equal 1, @payroll.payroll_deductions.where(label: "Late / UT").count
  end

  # --- Cash-advance refund on destroy ---

  test "destroying a payroll refunds its cash-advance installments and clears the ledger" do
    ca = employees(:one).cash_advances.create!(principal: 1000, installment_amount: 400, balance: 600)
    ca.payments.create!(payroll: @payroll, amount: 400)

    assert_difference -> { CashAdvancePayment.count }, -1 do
      @payroll.destroy # must not raise a foreign-key violation
    end
    assert_equal 1000.0, ca.reload.balance.to_f
  end

  test "destroying a payroll re-opens a cash advance that had been paid off" do
    ca = employees(:one).cash_advances.create!(principal: 1000, installment_amount: 400, balance: 0, status: :paid_off)
    ca.payments.create!(payroll: @payroll, amount: 400)

    @payroll.destroy
    ca.reload
    assert_equal 400.0, ca.balance.to_f
    assert ca.active?
  end

  # --- Reimbursements (additions to pay) ---

  test "reimbursement pending applies as an addition and increases net pay" do
    payroll = payrolls(:one)
    payroll.update!(gross_pay: 1000)
    payroll.payroll_deductions.destroy_all
    payroll.employee.pending_deductions.destroy_all
    payroll.employee.pending_deductions.create!(description: "Uniform", amount: 200)
    payroll.employee.pending_deductions.create!(description: "Transport refund", amount: 150, kind: :reimbursement)

    payroll.apply_pending_deductions
    payroll.calculate_final_amounts!
    payroll.reload

    assert_equal 200.0, payroll.total_deductions.to_f,     "reimbursement must be excluded from deductions"
    assert_equal 150.0, payroll.total_reimbursements.to_f
    assert_equal 950.0, payroll.net_pay.to_f,              "net = 1000 - 200 + 150"
    assert_equal [ "Transport refund" ], payroll.reimbursement_line_items.map(&:label)
    assert_not_includes payroll.deduction_line_items.map(&:label), "Transport refund"
  end

  test "apply_reimbursements rebuilds line items idempotently and skips blanks" do
    payroll = payrolls(:one)
    payroll.payroll_deductions.destroy_all

    payroll.apply_reimbursements([ { description: "Transport", amount: 100 }, { description: "", amount: 50 }, { description: "Zero", amount: 0 } ])
    assert_equal [ "Transport" ], payroll.reload.reimbursement_line_items.map(&:label)
    assert_equal 100.0, payroll.total_reimbursements

    # rebuild replaces rather than appends
    payroll.apply_reimbursements([ { description: "Supplies", amount: 250 } ])
    assert_equal [ "Supplies" ], payroll.reload.reimbursement_line_items.map(&:label)

    # empty clears them
    payroll.apply_reimbursements([])
    assert_equal 0, payroll.reload.reimbursement_line_items.count
  end

  test "reimbursement is still paid when deductions zero out the salary" do
    payroll = payrolls(:one)
    payroll.update!(gross_pay: 100)
    payroll.payroll_deductions.destroy_all
    payroll.employee.pending_deductions.destroy_all
    payroll.employee.pending_deductions.create!(description: "Big loan", amount: 500)
    payroll.employee.pending_deductions.create!(description: "Medical refund", amount: 80, kind: :reimbursement)

    payroll.apply_pending_deductions
    payroll.calculate_final_amounts!
    payroll.reload

    # max(100 - 500, 0) + 80
    assert_equal 80.0, payroll.net_pay.to_f
  end
end
