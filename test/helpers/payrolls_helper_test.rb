require "test_helper"

class PayrollsHelperTest < ActionView::TestCase
  test "resolves a company's logo under logos/" do
    assert_equal "logos/pharmacare.png", company_logo_path("PHARMACARE")
    assert_equal "logos/smt_properties.png", company_logo_path("SMT PROPERTIES")
    assert_equal "logos/a_w.png", company_logo_path("A&W")
  end

  test "falls back to the default logo when none exists" do
    assert_equal "default_logo.png", company_logo_path("Gravel & Sand")
    assert_equal "default_logo.png", company_logo_path("Nonexistent Co")
  end

  test "blank company uses the default logo" do
    assert_equal "default_logo.png", company_logo_path("")
    assert_equal "default_logo.png", company_logo_path(nil)
  end
end
