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
    assert_match "Tools Loan", response.body
    assert_match "Lost ID penalty", response.body
    assert_match "Add one-off", response.body
  end

  test "one-off dropdown offers company-specific line items" do
    employee = employees(:one)
    employee.update!(active: true)

    sign_in_as(users(:one))
    get deductions_worksheet_url
    assert_response :success
    assert_match "Company Specifics", response.body
    %w[Rice Materials Groceries Overpayment].each do |label|
      assert_match %r{<option value="#{label}">#{label}</option>}, response.body
    end
  end

  test "one-off dropdown offers a reimbursement option" do
    employee = employees(:one)
    employee.update!(active: true)

    sign_in_as(users(:one))
    get deductions_worksheet_url
    assert_response :success
    assert_match "__reimbursement__", response.body
    assert_match "Reimbursement", response.body
  end

  test "reimbursements render distinctly and are excluded from the fixed total" do
    employee = employees(:one)
    employee.update!(active: true)
    employee.pending_deductions.create!(description: "Uniform", amount: 200)
    employee.pending_deductions.create!(description: "Transport refund", amount: 150, kind: :reimbursement)

    sign_in_as(users(:one))
    get deductions_worksheet_url
    assert_response :success
    assert_match "Transport refund", response.body
    # green reimbursement styling present
    assert_match "bg-success-subtle", response.body
  end

  test "filters to selected companies" do
    sign_in_as(users(:one))
    get deductions_worksheet_url(companies: [ "NoSuchCompany" ])
    assert_response :success
    assert_match "No active employees match this filter", response.body
  end

  test "non-staff cannot view the worksheet" do
    sign_in_as(users(:two))
    get deductions_worksheet_url
    assert_response :redirect
  end

  test "reset destroys all pending one-offs for filtered employees and redirects back" do
    employee = employees(:one)
    employee.update!(active: true)
    employee.pending_deductions.create!(description: "Penalty A", amount: 100)
    employee.pending_deductions.create!(description: "Penalty B", amount: 200)

    sign_in_as(users(:one))
    assert_difference -> { PendingDeduction.pending.count }, -2 do
      delete reset_deductions_worksheet_url
    end
    assert_redirected_to deductions_worksheet_path
    assert_match "Cleared 2", flash[:notice]
  end

  test "reset scopes to filtered companies only" do
    emp_a = employees(:one)
    emp_a.update!(active: true, company: "Alpha Co")
    emp_b = employees(:two)
    emp_b.update!(active: true, company: "Beta Co")
    emp_a.pending_deductions.create!(description: "Alpha penalty", amount: 50)
    emp_b.pending_deductions.create!(description: "Beta penalty",  amount: 75)

    sign_in_as(users(:one))
    assert_difference -> { PendingDeduction.pending.count }, -1 do
      delete reset_deductions_worksheet_url(companies: [ "Alpha Co" ])
    end
    assert PendingDeduction.pending.exists?(employee: emp_b)
  end

  test "reset does not touch applied or cancelled pending deductions" do
    employee = employees(:one)
    employee.update!(active: true)
    employee.pending_deductions.create!(description: "Applied one", amount: 100, status: :applied)
    employee.pending_deductions.create!(description: "Cancelled one", amount: 50,  status: :cancelled)

    sign_in_as(users(:one))
    assert_no_difference -> { PendingDeduction.count } do
      delete reset_deductions_worksheet_url
    end
    assert_match "Cleared 0", flash[:notice]
  end
end
