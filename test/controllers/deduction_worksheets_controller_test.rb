require "test_helper"

class DeductionWorksheetsControllerTest < ActionDispatch::IntegrationTest
  test "staff see standing + pending deductions and the inline add form" do
    employee = employees(:one)
    employee.update!(active: true)
    deduction = Deduction.create!(name: "Tools Loan", amount: 400, amount_type: :fixed, active: true, category_kind: :standard)
    EmployeeDeduction.create!(employee: employee, deduction: deduction, amount: 400)
    employee.pending_deductions.create!(description: "Lost ID penalty", amount: 150)

    sign_in_as(users(:one))
    get deductions_worksheet_url
    assert_response :success
    assert_match "Deductions Worksheet", response.body
    assert_match "Tools Loan", response.body          # standing
    assert_match "Lost ID penalty", response.body      # pending one-off
    assert_match "Add one-off", response.body          # inline add form (staff)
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
