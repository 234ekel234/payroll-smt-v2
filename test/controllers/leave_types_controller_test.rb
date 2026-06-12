require "test_helper"

class LeaveTypesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @leave_type = leave_types(:vacation)
  end

  # --- Reads: any signed-in user ---

  test "signed-in users can view the index" do
    sign_in_as(users(:two)) # viewer
    get leave_types_url
    assert_response :success
    assert_match "Vacation Leave", response.body
  end

  test "signed-in users can view a leave type" do
    sign_in_as(users(:hr))
    get leave_type_url(@leave_type)
    assert_response :success
  end

  # --- Writes: admin only ---

  test "admin can create a leave type and the code is upcased" do
    sign_in_as(users(:one))
    assert_difference -> { LeaveType.count }, 1 do
      post leave_types_url, params: { leave_type: {
        name: "Emergency Leave", code: "el", color: "danger",
        paid: "0", requires_approval: "1", active: "1", default_annual_credits: "3"
      } }
    end
    assert_redirected_to leave_types_path
    created = LeaveType.find_by(name: "Emergency Leave")
    assert_equal "EL", created.code
    assert_equal false, created.paid
  end

  test "admin can update a leave type" do
    sign_in_as(users(:one))
    patch leave_type_url(@leave_type), params: { leave_type: { name: "Annual Leave" } }
    assert_redirected_to leave_types_path
    assert_equal "Annual Leave", @leave_type.reload.name
  end

  test "admin can destroy a leave type" do
    sign_in_as(users(:one))
    assert_difference -> { LeaveType.count }, -1 do
      delete leave_type_url(@leave_type)
    end
    assert_redirected_to leave_types_path
  end

  # --- Validation ---

  test "blank name is rejected" do
    sign_in_as(users(:one))
    assert_no_difference -> { LeaveType.count } do
      post leave_types_url, params: { leave_type: { name: "", code: "XX", color: "primary" } }
    end
    assert_response :unprocessable_entity
  end

  test "duplicate code (case-insensitive) is rejected" do
    sign_in_as(users(:one))
    assert_no_difference -> { LeaveType.count } do
      post leave_types_url, params: { leave_type: { name: "Dup", code: "vl", color: "primary" } }
    end
    assert_response :unprocessable_entity
  end

  test "invalid color is rejected" do
    sign_in_as(users(:one))
    assert_no_difference -> { LeaveType.count } do
      post leave_types_url, params: { leave_type: { name: "Weird", code: "WD", color: "neon" } }
    end
    assert_response :unprocessable_entity
  end

  # --- Authorization ---

  test "non-admins cannot create a leave type" do
    sign_in_as(users(:hr)) # staff, but not admin
    assert_no_difference -> { LeaveType.count } do
      post leave_types_url, params: { leave_type: { name: "Nope", code: "NP", color: "primary" } }
    end
    assert_response :redirect
  end
end
