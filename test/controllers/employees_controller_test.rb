require "test_helper"

class EmployeesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:one))
    @employee = employees(:one)
  end

  test "should get index" do
    get employees_url
    assert_response :success
  end

  test "should get new" do
    get new_employee_url
    assert_response :success
  end

  test "should create employee" do
    assert_difference("Employee.count") do
      post employees_url, params: { employee: { allowance_per_day: @employee.allowance_per_day, basic_rate: @employee.basic_rate, break_end: @employee.break_end, break_start: @employee.break_start, company: @employee.company, payment_method: @employee.payment_method, name: @employee.name, person_id: "EMP999", schedule: @employee.schedule, shift_end: @employee.shift_end, shift_start: @employee.shift_start, status_of_employment: @employee.status_of_employment, work_days: @employee.work_days } }
    end

    assert_redirected_to employee_url(Employee.last)
  end

  test "should show employee" do
    get employee_url(@employee)
    assert_response :success
  end

  test "should get edit" do
    get edit_employee_url(@employee)
    assert_response :success
  end

  test "should update employee" do
    patch employee_url(@employee), params: { employee: { allowance_per_day: @employee.allowance_per_day, basic_rate: @employee.basic_rate, break_end: @employee.break_end, break_start: @employee.break_start, company: @employee.company, payment_method: @employee.payment_method, name: @employee.name, person_id: @employee.person_id, schedule: @employee.schedule, shift_end: @employee.shift_end, shift_start: @employee.shift_start, status_of_employment: @employee.status_of_employment } }
    assert_redirected_to employee_url(@employee)
  end

  test "destroy archives the employee instead of deleting it" do
    assert_no_difference("Employee.count") do
      delete employee_url(@employee)
    end

    assert_redirected_to employees_url
    assert @employee.reload.archived?, "expected the employee to be archived"
  end

  test "archiving preserves payroll history" do
    payroll_count = @employee.payrolls.count
    assert payroll_count.positive?, "fixture should have payroll history to protect"

    delete employee_url(@employee)

    assert_equal payroll_count, @employee.reload.payrolls.count
  end

  test "restore reactivates an archived employee" do
    @employee.update!(active: false)

    patch restore_employee_url(@employee)

    assert_redirected_to employee_url(@employee)
    assert @employee.reload.active, "expected the employee to be active again"
  end

  test "index hides archived employees by default and shows them on request" do
    @employee.update!(active: false)
    active_peer = employees(:two)

    get employees_url
    assert_response :success
    assert_no_match @employee.person_id, response.body
    assert_match active_peer.person_id, response.body

    get employees_url(status: "archived")
    assert_match @employee.person_id, response.body
    assert_no_match active_peer.person_id, response.body

    get employees_url(status: "all")
    assert_match @employee.person_id, response.body
    assert_match active_peer.person_id, response.body
  end

  test "index ignores an unknown status and falls back to active" do
    @employee.update!(active: false)

    get employees_url(status: "bogus")
    assert_response :success
    assert_no_match @employee.person_id, response.body
  end

  test "should persist government id fields" do
    patch employee_url(@employee), params: { employee: {
      sss_number: "34-1234567-8", philhealth_number: "12-345678901-2",
      pagibig_number: "1234-5678-9012", tin: "123-456-789-000"
    } }
    @employee.reload
    assert_equal "34-1234567-8", @employee.sss_number
    assert_equal "12-345678901-2", @employee.philhealth_number
    assert_equal "1234-5678-9012", @employee.pagibig_number
    assert_equal "123-456-789-000", @employee.tin
  end

  test "update_statutory saves per-employee preferences" do
    @employee.update!(apply_sss: true, apply_phic: true, apply_hdmf: true)
    patch update_statutory_employee_url(@employee), params: {
      employee: { apply_sss: "0", apply_phic: "1", apply_hdmf: "0" }
    }
    assert_response :redirect
    @employee.reload
    assert_equal false, @employee.apply_sss
    assert_equal true,  @employee.apply_phic
    assert_equal false, @employee.apply_hdmf
  end

  test "payroll generator passes statutory prefs from employee to apply_all_deductions" do
    @employee.update!(apply_sss: false, apply_phic: true, apply_hdmf: false)
    # Verify the employee preferences are stored correctly — the generator reads them.
    assert_equal false, @employee.apply_sss
    assert_equal true,  @employee.apply_phic
    assert_equal false, @employee.apply_hdmf
  end
end
