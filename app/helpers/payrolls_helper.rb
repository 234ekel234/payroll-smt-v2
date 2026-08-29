module PayrollsHelper
  # Resolves a company's payslip logo, e.g. "SMT Properties" -> "logos/smt_properties.png".
  # Falls back to "default_logo.png" when the company has no logo asset.
  def company_logo_path(company_name)
    return "default_logo.png" if company_name.blank?

    logical_path = "logos/#{company_name.parameterize.underscore}.png"
    logo_asset_exists?(logical_path) ? logical_path : "default_logo.png"
  end

  # Resolves a company's payslip accent color from its Company record, falling
  # back to the app default. Memoized per request so bulk print (many payrolls,
  # same handful of companies) doesn't issue one query per slip.
  def company_brand_color(company_name)
    return Company::DEFAULT_BRAND_COLOR if company_name.blank?

    @_company_brand_colors ||= {}
    @_company_brand_colors[company_name] ||=
      Company.find_by(name: company_name)&.brand_color_or_default || Company::DEFAULT_BRAND_COLOR
  end

  # Labels an equivalent-day count for the payslip breakdown: "1 day",
  # "0.75 days", "2.5 days". Trailing zeros are dropped so a whole day reads as a
  # whole number. Returns nil for zero so the caller can skip the line entirely
  # rather than printing "0 days" under every empty category.
  def equivalent_days_label(days)
    days = days.to_f.round(2)
    return nil if days.zero?

    figure = (days == days.to_i) ? days.to_i : days
    "#{figure} #{'day'.pluralize(days == 1 ? 1 : 2)}"
  end

  # Compact "7h 30m" for a minute count; "—" for nothing, so empty cells in the
  # attendance table read as blank rather than a row of zeroes.
  def minutes_as_hm(minutes)
    minutes = minutes.to_i
    return "—" if minutes.zero?
    return "#{minutes}m" if minutes < 60

    "#{minutes / 60}h #{format('%02d', minutes % 60)}m"
  end

  private

  # Propshaft-safe existence check (the app uses Propshaft, not Sprockets).
  def logo_asset_exists?(logical_path)
    Rails.application.assets.load_path.find(logical_path).present?
  rescue StandardError
    false
  end
end
