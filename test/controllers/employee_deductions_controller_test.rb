require "test_helper"

class EmployeeDeductionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @employee = employees(:one)
    @assignment = employee_deductions(:one) # employees(:one) + deductions(:one)
  end

  test "the employee page shows the standing deductions section" do
    sign_in_as(users(:one))
    get employee_url(@employee)
    assert_response :success
    assert_match "Standing Deductions", response.body
  end

  test "staff can add a standing deduction with an override amount" do
    sign_in_as(users(:one))
    assert_difference -> { @employee.employee_deductions.count }, 1 do
      post employee_deductions_url, params: {
        employee_deduction: { employee_id: @employee.id, deduction_id: deductions(:two).id, amount: 250 }
      }
    end
    assert_equal 250.0, @employee.employee_deductions.find_by(deduction: deductions(:two)).amount
  end

  test "assigning the same deduction twice is rejected" do
    sign_in_as(users(:one))
    assert_no_difference -> { @employee.employee_deductions.count } do
      post employee_deductions_url, params: {
        employee_deduction: { employee_id: @employee.id, deduction_id: deductions(:one).id, amount: 100 }
      }
    end
  end

  test "staff can update amount and active" do
    sign_in_as(users(:one))
    patch employee_deduction_url(@assignment), params: {
      employee_deduction: { amount: 999, active: "0" }
    }
    @assignment.reload
    assert_equal 999.0, @assignment.amount
    assert_equal false, @assignment.active
  end

  test "staff can remove a standing deduction" do
    sign_in_as(users(:one))
    assert_difference -> { EmployeeDeduction.count }, -1 do
      delete employee_deduction_url(@assignment)
    end
  end

  test "non-staff cannot add a standing deduction" do
    sign_in_as(users(:two)) # viewer
    assert_no_difference -> { EmployeeDeduction.count } do
      post employee_deductions_url, params: {
        employee_deduction: { employee_id: @employee.id, deduction_id: deductions(:two).id, amount: 100 }
      }
    end
    assert_response :redirect
  end
end
