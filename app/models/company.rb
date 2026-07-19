class Company < ApplicationRecord
  has_paper_trail

  # Fallback payslip accent color (app indigo) when a company has none set.
  DEFAULT_BRAND_COLOR = "#4f46e5".freeze

  scope :active, -> { where(active: true) }

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :brand_color, format: { with: /\A#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})\z/,
                                     message: "must be a hex color like #4f46e5" },
                          allow_blank: true

  before_validation :normalize_name

  # The payslip accent color for this company, or the app default when unset.
  def brand_color_or_default
    brand_color.presence || DEFAULT_BRAND_COLOR
  end

  # Returns readable text (black or white) to place ON a given background hex,
  # chosen by perceived luminance so a light brand color doesn't get white text.
  # `dark`/`light` let callers pick their own formats (e.g. "000000" for Excel).
  def self.readable_text_color(hex, dark: "#000000", light: "#ffffff")
    h = hex.to_s.delete("#")
    h = h.chars.map { |ch| ch * 2 }.join if h.length == 3
    return light unless h.length == 6

    r = h[0, 2].to_i(16)
    g = h[2, 2].to_i(16)
    b = h[4, 2].to_i(16)
    luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
    luminance > 0.6 ? dark : light
  end

  # Employees are still linked by the `company` string (which also keys the Excel
  # template + logo). This convenience association lets a Company reach its staff.
  def employees
    Employee.where(company: name)
  end

  def employee_count
    employees.count
  end

  private

  def normalize_name
    self.name = name.strip if name.present?
  end
end
