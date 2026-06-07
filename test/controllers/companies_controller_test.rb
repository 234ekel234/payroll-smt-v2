require "test_helper"

class CompaniesControllerTest < ActionDispatch::IntegrationTest
  setup { @company = companies(:smt) }

  test "admin can manage companies" do
    sign_in_as(users(:one))

    get companies_url
    assert_response :success

    get new_company_url
    assert_response :success

    assert_difference "Company.count", 1 do
      post companies_url, params: { company: { name: "New Co", payroll_cutoff: "Monthly" } }
    end
    assert_redirected_to companies_path

    patch company_url(@company), params: { company: { bank_name: "BPI" } }
    assert_redirected_to companies_path
    assert_equal "BPI", @company.reload.bank_name
  end

  test "rejects duplicate company name" do
    sign_in_as(users(:one))
    assert_no_difference "Company.count" do
      post companies_url, params: { company: { name: @company.name } }
    end
    assert_response :unprocessable_entity
  end

  test "non-admin cannot access companies" do
    sign_in_as(users(:hr))
    get companies_url
    assert_redirected_to root_path

    sign_in_as(users(:two))
    get companies_url
    assert_redirected_to root_path
  end
end
