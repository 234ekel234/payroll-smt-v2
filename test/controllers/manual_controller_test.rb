require "test_helper"

class ManualControllerTest < ActionDispatch::IntegrationTest
  test "signed-in user can view the manual rendered as HTML" do
    sign_in_as(users(:two)) # viewer — manual is available to everyone
    get manual_url
    assert_response :success
    assert_select "div.manual-content"
    assert_select "h1" # markdown rendered to headings
  end

  test "requires sign-in" do
    get manual_url
    assert_redirected_to new_session_path
  end
end
