require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:one)) } # admin

  test "admin lists users" do
    get users_url
    assert_response :success
  end

  test "admin creates a user with a role" do
    assert_difference "User.count", 1 do
      post users_url, params: { user: {
        name: "New HR", email_address: "newhr@example.com", role: "hr",
        password: "secret123", password_confirmation: "secret123"
      } }
    end
    assert_redirected_to users_path
    assert User.find_by(email_address: "newhr@example.com").hr?
  end

  test "admin updates a user role without changing blank password" do
    target = users(:two) # viewer
    digest_before = target.password_digest
    patch user_url(target), params: { user: {
      email_address: target.email_address, role: "hr", password: "", password_confirmation: ""
    } }
    assert_redirected_to users_path
    target.reload
    assert target.hr?
    assert_equal digest_before, target.password_digest
  end

  test "admin cannot delete own account" do
    assert_no_difference "User.count" do
      delete user_url(users(:one))
    end
    assert_equal "You can't delete your own account.", flash[:alert]
  end

  test "cannot demote the last admin" do
    # Make users(:one) the only admin, then try to demote them to viewer.
    User.where.not(id: users(:one).id).where(role: :admin).update_all(role: :viewer)

    patch user_url(users(:one)), params: { user: {
      email_address: users(:one).email_address, role: "viewer"
    } }
    assert_redirected_to users_path
    assert users(:one).reload.admin?, "last admin must not be demotable"
  end

  test "admin deletes another user" do
    target = users(:two)
    assert_difference "User.count", -1 do
      delete user_url(target)
    end
    assert_redirected_to users_path
  end
end
