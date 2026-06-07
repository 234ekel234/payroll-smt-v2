require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  test "root requires sign-in" do
    get root_url
    assert_redirected_to new_session_path
  end

  test "signed-in user sees the dashboard with company breakdown" do
    sign_in_as(users(:two)) # viewer
    get root_url
    assert_response :success
    assert_match "Dashboard", response.body
    assert_match "Company Breakdown", response.body
  end

  test "admin sees recent activity panel" do
    sign_in_as(users(:one))
    # generate at least one audited change
    employees(:one).update!(name: "Activity Source")
    get root_url
    assert_response :success
    assert_match "Recent Activity", response.body
  end

  test "non-admin does not see recent activity panel" do
    sign_in_as(users(:hr))
    get root_url
    assert_no_match "Recent Activity", response.body
  end

  test "year filter is accepted" do
    sign_in_as(users(:one))
    get root_url(year: 2025)
    assert_response :success
  end
end
