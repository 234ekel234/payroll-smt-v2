require "test_helper"

class PaymentMethodTest < ActiveSupport::TestCase
  test "derives a stable key from the label and applies default icon/color" do
    pm = PaymentMethod.create!(label: "PNB Bank Transfer")
    assert_equal "pnb_bank_transfer", pm.key
    assert_equal PaymentMethod::DEFAULT_ICON, pm.icon
    assert_equal PaymentMethod::DEFAULT_COLOR, pm.color
  end

  test "key is fixed after creation even if the label changes" do
    pm = PaymentMethod.create!(label: "Check")
    pm.update!(label: "Company Check")
    assert_equal "check", pm.reload.key
  end

  test "requires a unique label" do
    dup = PaymentMethod.new(label: "cash")
    assert_not dup.valid?
  end

  test "in_use? reflects whether any employee references the key" do
    assert payment_methods(:cash).in_use? # employee fixtures use cash
    assert_not PaymentMethod.create!(label: "Unused Method").in_use?
  end
end
