require "test_helper"

class CompanyTest < ActiveSupport::TestCase
  test "brand_color_or_default falls back to the app default when blank" do
    assert_equal Company::DEFAULT_BRAND_COLOR, Company.new(name: "A").brand_color_or_default
    assert_equal Company::DEFAULT_BRAND_COLOR, Company.new(name: "A", brand_color: "").brand_color_or_default
    assert_equal "#c0392b", Company.new(name: "A", brand_color: "#c0392b").brand_color_or_default
  end

  test "accepts 3- and 6-digit hex brand colors and blank" do
    assert Company.new(name: "A", brand_color: "#abc").valid?
    assert Company.new(name: "B", brand_color: "#4f46e5").valid?
    assert Company.new(name: "C", brand_color: "").valid?
    assert Company.new(name: "D", brand_color: nil).valid?
  end

  test "rejects a malformed brand color" do
    company = Company.new(name: "A", brand_color: "red")
    assert_not company.valid?
    assert_includes company.errors[:brand_color].join, "hex color"
  end
end
