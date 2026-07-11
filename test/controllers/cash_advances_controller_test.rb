require "test_helper"

class CashAdvancesControllerTest < ActionDispatch::IntegrationTest
  setup { @employee = employees(:one) }

  test "staff can record a cash advance" do
    sign_in_as(users(:hr))
    assert_difference "CashAdvance.count", 1 do
      post cash_advances_url, params: { cash_advance: {
        employee_id: @employee.id, description: "Advance", principal: 1000, installment_amount: 250
      } }
    end
    assert_equal 1000.0, CashAdvance.last.balance.to_f
  end

  test "viewer cannot record a cash advance" do
    sign_in_as(users(:two))
    assert_no_difference "CashAdvance.count" do
      post cash_advances_url, params: { cash_advance: {
        employee_id: @employee.id, principal: 1000, installment_amount: 250
      } }
    end
    assert_redirected_to root_path
  end

  test "staff can pause, skip, and resume a cash advance" do
    sign_in_as(users(:hr))
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 200)

    patch pause_cash_advance_url(ca)
    assert ca.reload.paused?

    patch resume_cash_advance_url(ca)
    assert_not ca.reload.paused?

    patch skip_cash_advance_url(ca)
    assert ca.reload.skip_next?
  end

  test "staff can update the installment amount on an active advance" do
    sign_in_as(users(:hr))
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 200)
    patch cash_advance_url(ca), params: { cash_advance: { installment_amount: 350 } }
    assert_equal 350.0, ca.reload.installment_amount.to_f
  end

  test "editing the principal on a fresh advance syncs the balance" do
    sign_in_as(users(:hr))
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 200)
    patch cash_advance_url(ca), params: { cash_advance: { principal: 1500 } }
    ca.reload
    assert_equal 1500.0, ca.principal.to_f
    assert_equal 1500.0, ca.balance.to_f
  end

  test "principal is locked once installments have been collected" do
    sign_in_as(users(:hr))
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 200)
    payroll = Payroll.create!(employee: @employee, start_date: Date.new(2026, 5, 1),
                              end_date: Date.new(2026, 5, 15), gross_pay: 5000, net_pay: 5000, status: "draft")
    payroll.apply_all_deductions # collects one installment

    patch cash_advance_url(ca), params: { cash_advance: { principal: 5000, installment_amount: 300 } }
    ca.reload
    assert_equal 1000.0, ca.principal.to_f, "principal is locked after collection"
    assert_equal 300.0, ca.installment_amount.to_f, "installment is still editable"
  end

  test "cannot edit a cancelled advance" do
    sign_in_as(users(:hr))
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 200, status: :cancelled)
    patch cash_advance_url(ca), params: { cash_advance: { installment_amount: 999 } }
    assert_equal 200.0, ca.reload.installment_amount.to_f
  end

  test "cannot delete a cash advance that has installment history" do
    sign_in_as(users(:one))
    ca = @employee.cash_advances.create!(principal: 1000, installment_amount: 250)
    payroll = Payroll.create!(employee: @employee, start_date: Date.new(2026, 5, 1),
                              end_date: Date.new(2026, 5, 15), gross_pay: 5000, net_pay: 5000, status: "draft")
    payroll.apply_all_deductions

    assert_no_difference "CashAdvance.count" do
      delete cash_advance_url(ca)
    end
  end
end
