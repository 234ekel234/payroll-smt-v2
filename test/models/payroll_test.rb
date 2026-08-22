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

  # --- apply_amount_fields only clears what it can rebuild ---

  test "apply_amount_fields keeps a column-backed line the form cannot rebuild" do
    # A recurring master in a column-backed category whose name is not one of
    # COLUMN_MAP's labels — there is no amount field that would restore it.
    @payroll.payroll_deductions.create!(
      amount: 250, category: :government_loan, label: "Pag Ibig Loan", note: "Recurring Deduction"
    )

    @payroll.apply_amount_fields("sss_amount" => 300, "hdmf_loan" => 0)

    assert_equal 250.0, @payroll.reload.deduction_amount("Pag Ibig Loan"),
                 "a line item with no matching amount field must survive an edit-save"
    assert_equal 300.0, @payroll.deduction_amount("SSS")
  end

  test "apply_amount_fields leaves categories whose columns were not submitted" do
    @payroll.payroll_deductions.create!(amount: 90, category: :goods, label: "Rice", note: "Rice")

    # Only a statutory column is submitted; the goods column is absent entirely.
    @payroll.apply_amount_fields("sss_amount" => 100)

    assert_equal 90.0, @payroll.reload.deduction_amount("Rice")
  end

  test "apply_amount_fields still clears a submitted column left blank" do
    @payroll.payroll_deductions.create!(amount: 90, category: :goods, label: "Rice", note: "Rice")

    @payroll.apply_amount_fields("rice_deduction" => "")

    assert_equal 0.0, @payroll.reload.deduction_amount("Rice")
  end

  # --- Cash-advance ledger stays in step with an edited payslip ---

  def cash_advance_payroll(balance: 600, installment: 400, collected: 400, status: :active)
    ca = employees(:one).cash_advances.create!(
      principal: 1000, installment_amount: installment, balance: balance, status: status
    )
    ca.payments.create!(payroll: @payroll, amount: collected)
    @payroll.payroll_deductions.create!(
      amount: collected, category: :cash_advance, label: "Cash Advance", note: "Cash Advance Installment"
    )
    ca
  end

  test "reducing the Cash Advance figure refunds the difference to the advance" do
    ca = cash_advance_payroll

    @payroll.apply_amount_fields("cash_advance" => 150)
    @payroll.sync_cash_advance_ledger!

    assert_equal 850.0, ca.reload.balance.to_f, "600 outstanding + 250 refunded"
    assert_equal 150.0, ca.payments.sum(:amount).to_f
  end

  test "clearing the Cash Advance figure removes the payment and restores the balance" do
    ca = cash_advance_payroll

    @payroll.apply_amount_fields("cash_advance" => 0)
    @payroll.sync_cash_advance_ledger!

    assert_equal 1000.0, ca.reload.balance.to_f
    assert_empty ca.payments, "a zero installment is removed, not stored as a zero row"
  end

  test "raising the Cash Advance figure collects the difference from the advance" do
    ca = cash_advance_payroll

    @payroll.apply_amount_fields("cash_advance" => 500)
    @payroll.sync_cash_advance_ledger!

    assert_equal 500.0, ca.reload.balance.to_f, "600 outstanding - 100 further collected"
    assert_equal 500.0, ca.payments.sum(:amount).to_f
  end

  test "a raise beyond the outstanding balance collects only what the advance owes" do
    ca = cash_advance_payroll(balance: 100)

    @payroll.apply_amount_fields("cash_advance" => 5000)
    @payroll.sync_cash_advance_ledger!

    assert_equal 0.0, ca.reload.balance.to_f, "cannot collect past the outstanding balance"
    assert ca.paid_off?
    assert_equal 500.0, ca.payments.sum(:amount).to_f, "400 already collected + the 100 still owed"
  end

  test "reducing the figure re-opens an advance that had been paid off" do
    ca = cash_advance_payroll(balance: 0, status: :paid_off)

    @payroll.apply_amount_fields("cash_advance" => 100)
    @payroll.sync_cash_advance_ledger!

    ca.reload
    assert_equal 300.0, ca.balance.to_f
    assert ca.active?
  end

  test "a cancelled advance is not revived by a ledger correction" do
    ca = cash_advance_payroll(balance: 600, status: :cancelled)

    @payroll.apply_amount_fields("cash_advance" => 100)
    @payroll.sync_cash_advance_ledger!

    ca.reload
    assert_equal 900.0, ca.balance.to_f
    assert ca.cancelled?, "a written-off advance stays written off"
  end

  test "an unchanged Cash Advance figure leaves the ledger untouched" do
    ca = cash_advance_payroll

    @payroll.apply_amount_fields("cash_advance" => 400)
    assert_no_difference -> { CashAdvancePayment.count } do
      @payroll.sync_cash_advance_ledger!
    end
    assert_equal 600.0, ca.reload.balance.to_f
  end

  test "sync is a no-op when nothing was collected against an advance" do
    @payroll.payroll_deductions.create!(
      amount: 300, category: :cash_advance, label: "Cash Advance", note: "manual"
    )

    assert_nothing_raised { @payroll.sync_cash_advance_ledger! }
    assert_equal 300.0, @payroll.reload.deduction_amount("Cash Advance")
  end
end
