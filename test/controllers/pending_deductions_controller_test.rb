require "test_helper"

class PendingDeductionsControllerTest < ActionDispatch::IntegrationTest
  setup { @employee = employees(:one) }

  test "staff can add a pending deduction" do
    sign_in_as(users(:hr))
    assert_difference "PendingDeduction.count", 1 do
      post pending_deductions_url, params: { pending_deduction: {
        employee_id: @employee.id, description: "Penalty", amount: 50
      } }
    end
  end

  test "staff can add a reimbursement (kind) via the same endpoint" do
    sign_in_as(users(:hr))
    assert_difference "PendingDeduction.count", 1 do
      post pending_deductions_url, params: { pending_deduction: {
        employee_id: @employee.id, description: "Transport refund", amount: 150, kind: "reimbursement"
      } }
    end
    assert PendingDeduction.last.reimbursement?
  end

  test "viewer cannot add a pending deduction" do
    sign_in_as(users(:two))
    assert_no_difference "PendingDeduction.count" do
      post pending_deductions_url, params: { pending_deduction: {
        employee_id: @employee.id, description: "Penalty", amount: 50
      } }
    end
    assert_redirected_to root_path
  end

  test "staff can cancel a pending deduction" do
    sign_in_as(users(:one))
    pd = @employee.pending_deductions.create!(description: "X", amount: 50)
    patch cancel_pending_deduction_url(pd)
    assert pd.reload.cancelled?
  end

  test "cannot cancel an already-applied pending deduction" do
    sign_in_as(users(:one))
    pd = @employee.pending_deductions.create!(description: "X", amount: 50, status: :applied)
    patch cancel_pending_deduction_url(pd)
    assert pd.reload.applied?
  end
end
