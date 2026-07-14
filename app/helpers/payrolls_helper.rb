module PayrollsHelper
  # Resolves a company's payslip logo, e.g. "SMT Properties" -> "logos/smt_properties.png".
  # Falls back to "default_logo.png" when the company has no logo asset.
  def company_logo_path(company_name)
    return "default_logo.png" if company_name.blank?

    logical_path = "logos/#{company_name.parameterize.underscore}.png"
    logo_asset_exists?(logical_path) ? logical_path : "default_logo.png"
  end

  private

  # Propshaft-safe existence check (the app uses Propshaft, not Sprockets).
  def logo_asset_exists?(logical_path)
    Rails.application.assets.load_path.find(logical_path).present?
  rescue StandardError
    false
  end
end
