require "test_helper"

class PaymentMethodsControllerTest < ActionDispatch::IntegrationTest
  test "admin can create a payment method" do
    sign_in_as(users(:one)) # admin
    assert_difference "PaymentMethod.count", 1 do
      post payment_methods_url, params: { payment_method: { label: "GCash", icon: "phone", color: "text-primary" } }
    end
    assert_equal "gcash", PaymentMethod.order(:created_at).last.key
  end

  test "non-admin cannot create a payment method" do
    sign_in_as(users(:hr))
    assert_no_difference "PaymentMethod.count" do
      post payment_methods_url, params: { payment_method: { label: "GCash" } }
    end
    assert_redirected_to root_path
  end

  test "deleting a method in use is blocked with a message" do
    sign_in_as(users(:one))
    assert_no_difference "PaymentMethod.count" do
      delete payment_method_url(payment_methods(:cash)) # employees use cash
    end
    assert_match(/still use it/, flash[:alert])
  end

  test "an unused method can be deleted" do
    sign_in_as(users(:one))
    unused = PaymentMethod.create!(label: "Unused")
    assert_difference "PaymentMethod.count", -1 do
      delete payment_method_url(unused)
    end
  end

  test "any signed-in user can view the list" do
    sign_in_as(users(:two)) # viewer
    get payment_methods_url
    assert_response :success
  end
end
