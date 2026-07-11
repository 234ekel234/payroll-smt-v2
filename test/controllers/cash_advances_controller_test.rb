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
