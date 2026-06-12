require "test_helper"

class AuditLogsControllerTest < ActionDispatch::IntegrationTest
  test "admin can view the audit log" do
    sign_in_as(users(:one))
    get audit_log_url
    assert_response :success
  end

  test "non-admins cannot view the audit log" do
    sign_in_as(users(:hr))
    get audit_log_url
    assert_redirected_to root_path

    sign_in_as(users(:two))
    get audit_log_url
    assert_redirected_to root_path
  end

  test "updating an audited record records a version with the acting user and changes" do
    sign_in_as(users(:one))
    employee = employees(:one)

    assert_difference -> { employee.versions.count }, 1 do
      patch employee_url(employee), params: { employee: { name: "Audited Name" } }
    end

    version = employee.versions.reorder(:created_at).last
    assert_equal users(:one).id.to_s, version.whodunnit
    assert_includes version.changeset.keys, "name"
  end

  test "audit log lists recorded changes" do
    sign_in_as(users(:one))
    patch employee_url(employees(:one)), params: { employee: { name: "Shown In Log" } }

    get audit_log_url
    assert_response :success
    assert_match "Employee", response.body
  end

  test "audit log can filter by record type" do
    sign_in_as(users(:one))
    get audit_log_url(item_type: "Payroll")
    assert_response :success
  end

  test "audit log can filter by acting user and date range" do
    sign_in_as(users(:one))
    patch employee_url(employees(:one)), params: { employee: { name: "Filtered" } }

    get audit_log_url(whodunnit: users(:one).id, date_from: Date.today.to_s, date_to: Date.today.to_s)
    assert_response :success
    assert_match "Filtered", response.body
  end

  test "audit log tolerates an invalid date filter" do
    sign_in_as(users(:one))
    get audit_log_url(date_from: "not-a-date")
    assert_response :success
  end

  test "per-record history shows only that record's versions" do
    sign_in_as(users(:one))
    emp   = employees(:one)
    other = employees(:two)
    patch employee_url(emp),   params: { employee: { name: "Mine Only" } }
    patch employee_url(other), params: { employee: { name: "Someone Else" } }

    get record_audit_log_url("Employee", emp.id)
    assert_response :success
    assert_match "Change History", response.body
    assert_match "Mine Only", response.body
    assert_no_match(/Someone Else/, response.body)
  end

  test "per-record history rejects an unknown record type" do
    sign_in_as(users(:one))
    get record_audit_log_url("Secret", 1)
    assert_redirected_to audit_log_path
  end

  test "non-admins cannot view per-record history" do
    sign_in_as(users(:hr))
    get record_audit_log_url("Employee", employees(:one).id)
    assert_redirected_to root_path
  end
end
