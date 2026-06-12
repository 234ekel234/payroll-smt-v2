require "test_helper"

class DeductionWorksheetsControllerTest < ActionDispatch::IntegrationTest
  test "staff can view the worksheet and see an employee's standing deduction" do
    employee = employees(:one)
    employee.update!(active: true)
    deduction = Deduction.create!(name: "Tools Loan", amount: 400, amount_type: :fixed, active: true, category_kind: :standard)
    EmployeeDeduction.create!(employee: employee, deduction: deduction, amount: 400)

    sign_in_as(users(:one))
    get deductions_worksheet_url
    assert_response :success
    assert_match "Deductions Worksheet", response.body
    assert_match "Tools Loan", response.body
  end

  test "filters to selected companies" do
    sign_in_as(users(:one))
    get deductions_worksheet_url(companies: [ "NoSuchCompany" ])
    assert_response :success
    assert_match "No active employees match this filter", response.body
  end

  test "non-staff cannot view the worksheet" do
    sign_in_as(users(:two)) # viewer
    get deductions_worksheet_url
    assert_response :redirect
  end
end
