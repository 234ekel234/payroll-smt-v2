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
end
