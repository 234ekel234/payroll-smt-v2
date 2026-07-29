require "test_helper"

class CashAdvanceTest < ActiveSupport::TestCase
  setup do
    @employee = employees(:one)
  end

  def new_payroll(start_d, end_d)
    Payroll.create!(employee: @employee, start_date: start_d, end_date: end_d,
                    gross_pay: 5000, net_pay: 5000, status: "draft")
  end

  test "balance defaults to principal on create" do
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 250)
    assert_equal 1000.0, ca.balance.to_f
    assert ca.active?
  end

  test "installment is deducted and balance reduced once per payroll" do
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 250)

    p1 = new_payroll(Date.new(2026, 5, 1), Date.new(2026, 5, 15))
    p1.apply_all_deductions
    assert_equal 250.0, p1.payroll_deductions.where(note: "Cash Advance Installment").sum(:amount).to_f
    assert_equal 750.0, ca.reload.balance.to_f

    p2 = new_payroll(Date.new(2026, 5, 16), Date.new(2026, 5, 31))
    p2.apply_all_deductions
    assert_equal 500.0, ca.reload.balance.to_f
  end

  test "re-generating a payroll does not double-deduct" do
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 250)
    p1 = new_payroll(Date.new(2026, 5, 1), Date.new(2026, 5, 15))

    p1.apply_all_deductions
    p1.apply_all_deductions # regenerate

    assert_equal 750.0, ca.reload.balance.to_f
    assert_equal 1, p1.payroll_deductions.where(note: "Cash Advance Installment").count
    assert_equal 1, ca.payments.count
  end

  test "final installment caps at remaining balance and marks paid off" do
    ca = @employee.cash_advances.create!(principal: 300, installment_amount: 250)

    p1 = new_payroll(Date.new(2026, 5, 1), Date.new(2026, 5, 15))
    p1.apply_all_deductions
    assert_equal 50.0, ca.reload.balance.to_f

    p2 = new_payroll(Date.new(2026, 5, 16), Date.new(2026, 5, 31))
    p2.apply_all_deductions
    assert_equal 50.0, p2.payroll_deductions.where(note: "Cash Advance Installment").sum(:amount).to_f
    assert ca.reload.paid_off?
    assert_equal 0.0, ca.balance.to_f
  end

  test "cancelled cash advances are not deducted" do
    @employee.cash_advances.create!(principal: 1000, installment_amount: 250, status: :cancelled)
    p1 = new_payroll(Date.new(2026, 5, 1), Date.new(2026, 5, 15))
    p1.apply_all_deductions
    assert_equal 0, p1.payroll_deductions.where(note: "Cash Advance Installment").count
  end

  test "installment is capped at available pay and never over-collects" do
    emp = Employee.create!(name: "Capped Worker", person_id: "CAP1", basic_rate: 500,
                           status_of_employment: "Regular", work_days: Employee::WORKDAY_DEFAULT)
    ca = emp.cash_advances.create!(principal: 1000, installment_amount: 400)
    # Only ₱300 of take-home this period (no other deductions), installment is ₱400.
    p1 = Payroll.create!(employee: emp, start_date: Date.new(2026, 5, 1),
                         end_date: Date.new(2026, 5, 15), gross_pay: 300, net_pay: 300, status: "draft")
    p1.apply_all_deductions

    assert_equal 300.0, ca.payments.sum(:amount).to_f, "collects only what was available, not the full installment"
    assert_equal 700.0, ca.reload.balance.to_f
    assert_equal 0.0, p1.reload.net_pay.to_f
  end

  test "no installment is collected when there is no take-home pay" do
    emp = Employee.create!(name: "Broke Worker", person_id: "CAP2", basic_rate: 500,
                           status_of_employment: "Regular", work_days: Employee::WORKDAY_DEFAULT)
    ca = emp.cash_advances.create!(principal: 1000, installment_amount: 400)
    p1 = Payroll.create!(employee: emp, start_date: Date.new(2026, 5, 1),
                         end_date: Date.new(2026, 5, 15), gross_pay: 0, net_pay: 0, status: "draft")
    p1.apply_all_deductions

    assert_equal 0, ca.payments.count
    assert_equal 1000.0, ca.reload.balance.to_f
  end

  test "installment is categorised as a cash advance, not a standard/misc line" do
    @employee.cash_advances.create!(principal: 1000, installment_amount: 250, description: "Emergency")
    p1 = new_payroll(Date.new(2026, 5, 1), Date.new(2026, 5, 15))
    p1.apply_all_deductions

    line = p1.payroll_deductions.find_by(label: "Cash Advance")
    assert line.cash_advance?, "installment should be in the cash_advance category"
    assert_not line.standard?
    assert_equal 250.0, p1.cash_advance.to_f # feeds the Company Specifics Cash Advance field
  end

  test "paused cash advances are not deducted" do
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 250, paused: true)
    p1 = new_payroll(Date.new(2026, 5, 1), Date.new(2026, 5, 15))
    p1.apply_all_deductions
    assert_equal 0, ca.payments.count
    assert_equal 1000.0, ca.reload.balance.to_f
  end

  test "skip_next skips one period, re-skips on regeneration, then resumes" do
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 200, skip_next: true)

    p1 = new_payroll(Date.new(2026, 5, 1), Date.new(2026, 5, 15))
    p1.apply_all_deductions
    ca.reload
    assert_equal 0, ca.payments.count, "the skipped period collects nothing"
    assert_not ca.skip_next?, "skip flag is consumed"
    assert_equal Date.new(2026, 5, 15), ca.skipped_until
    assert_equal 1000.0, ca.balance.to_f

    # Re-generating the SAME period still skips (idempotent, no double collection)
    p1.apply_all_deductions
    assert_equal 0, ca.reload.payments.count

    # The next period resumes collection automatically
    p2 = new_payroll(Date.new(2026, 5, 16), Date.new(2026, 5, 31))
    p2.apply_all_deductions
    assert_equal 1, ca.reload.payments.count
    assert_equal 800.0, ca.balance.to_f
  end
end
