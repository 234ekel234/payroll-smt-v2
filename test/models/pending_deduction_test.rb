require "test_helper"

class PendingDeductionTest < ActiveSupport::TestCase
  setup do
    @employee = employees(:one)
    # Isolate pending-deduction behavior from any recurring deductions the
    # employee fixture carries, so the asserted totals reflect only the pending one.
    @employee.employee_deductions.destroy_all
    @payroll = Payroll.create!(
      employee: @employee, start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 15),
      gross_pay: 5000, net_pay: 5000, status: "draft"
    )
  end

  test "pending deduction applies to payroll and becomes applied" do
    pd = @employee.pending_deductions.create!(description: "Tool penalty", amount: 100)

    @payroll.apply_all_deductions

    assert pd.reload.applied?
    assert_equal @payroll.id, pd.payroll_id
    line = @payroll.payroll_deductions.find_by(note: "Pending Deduction")
    assert line
    assert_equal 100.0, line.amount.to_f
    assert_equal 100.0, @payroll.reload.total_deductions.to_f
  end

  test "re-generating re-applies the same pending deduction without duplicating" do
    @employee.pending_deductions.create!(description: "Tool penalty", amount: 100)

    @payroll.apply_all_deductions
    @payroll.apply_all_deductions # regenerate

    assert_equal 1, @payroll.payroll_deductions.where(note: "Pending Deduction").count
    assert_equal 100.0, @payroll.reload.total_deductions.to_f
  end

  test "cancelled pending deductions are not applied" do
    @employee.pending_deductions.create!(description: "Voided", amount: 100, status: :cancelled)

    @payroll.apply_all_deductions

    assert_equal 0, @payroll.payroll_deductions.where(note: "Pending Deduction").count
  end

  test "requires a positive amount" do
    pd = @employee.pending_deductions.build(description: "X", amount: 0)
    assert_not pd.valid?
  end
end
