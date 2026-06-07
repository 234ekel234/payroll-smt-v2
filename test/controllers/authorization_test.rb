require "test_helper"

# Verifies the Phase B permission matrix is enforced server-side.
#   users(:one) = admin, users(:hr) = hr, users(:two) = viewer
class AuthorizationTest < ActionDispatch::IntegrationTest
  # --- Viewer: read-only everywhere ---

  test "viewer can read operational pages" do
    sign_in_as(users(:two))
    get employees_url
    assert_response :success
    get payrolls_url
    assert_response :success
  end

  test "viewer cannot create operational resources" do
    sign_in_as(users(:two))
    assert_no_difference "Employee.count" do
      post employees_url, params: { employee: { name: "Blocked", person_id: "BLK1", basic_rate: 1 } }
    end
    assert_redirected_to root_path
    assert_equal "You don't have permission to do that.", flash[:alert]
  end

  test "viewer cannot reach new/edit operational forms" do
    sign_in_as(users(:two))
    get new_employee_url
    assert_redirected_to root_path
  end

  # --- HR: operational writes yes, settings no ---

  test "hr can reach operational write forms" do
    sign_in_as(users(:hr))
    get new_employee_url
    assert_response :success
    get new_payroll_url
    assert_response :success
  end

  test "hr cannot write settings (admin only)" do
    sign_in_as(users(:hr))
    get new_shift_url
    assert_redirected_to root_path
    assert_no_difference "Shift.count" do
      post shifts_url, params: { shift: { name: "X" } }
    end
  end

  test "hr can still read settings pages" do
    sign_in_as(users(:hr))
    get shifts_url
    assert_response :success
  end

  # --- Admin: full access ---

  test "admin can write settings" do
    sign_in_as(users(:one))
    get new_shift_url
    assert_response :success
  end

  # --- User management is admin-only ---

  test "non-admin cannot access user management" do
    sign_in_as(users(:hr))
    get users_url
    assert_redirected_to root_path

    sign_in_as(users(:two))
    get users_url
    assert_redirected_to root_path
  end

  test "admin can access user management" do
    sign_in_as(users(:one))
    get users_url
    assert_response :success
  end
end
