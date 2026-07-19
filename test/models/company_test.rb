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

  test "readable_text_color picks white on dark and black on light backgrounds" do
    assert_equal "#ffffff", Company.readable_text_color("#4f46e5") # indigo (dark)
    assert_equal "#ffffff", Company.readable_text_color("#000000") # black
    assert_equal "#000000", Company.readable_text_color("#ffff00") # yellow (light)
    assert_equal "#000000", Company.readable_text_color("#ffffff") # white
    assert_equal "#000000", Company.readable_text_color("#fff")    # 3-digit expands
  end

  test "readable_text_color honors custom dark/light formats and bad input" do
    assert_equal "000000", Company.readable_text_color("#ffff00", dark: "000000", light: "FFFFFF")
    assert_equal "FFFFFF", Company.readable_text_color("#4f46e5", dark: "000000", light: "FFFFFF")
    # Unparseable input falls back to the light value.
    assert_equal "#ffffff", Company.readable_text_color("nope")
  end
end
