class PaymentMethod < ApplicationRecord
  # Audit trail (who changed what, when)
  has_paper_trail

  DEFAULT_ICON  = "wallet2"
  DEFAULT_COLOR = "text-muted"

  before_validation :apply_defaults
  before_validation :derive_key, on: :create

  validates :label, presence: true, uniqueness: { case_sensitive: false }
  validates :key, presence: true, uniqueness: true

  scope :active,  -> { where(active: true) }
  scope :ordered, -> { order(:position, :label) }

  # Employees reference a method by its `key` (a string), so a method that any
  # employee still uses cannot be deleted (the controller enforces this).
  def in_use?
    Employee.where(payment_method: key).exists?
  end

  def employees_count
    Employee.where(payment_method: key).count
  end

  # Display metadata used across the app (form, filters, icons).
  def meta
    { label: label, icon: icon.presence || DEFAULT_ICON, color: color.presence || DEFAULT_COLOR }
  end

  private

  def apply_defaults
    self.icon  = DEFAULT_ICON  if icon.blank?
    self.color = DEFAULT_COLOR if color.blank?
  end

  # The key is a stable identifier derived once from the label at creation.
  # It never changes afterwards, so employee references stay valid on rename.
  def derive_key
    self.key = label.to_s.parameterize.underscore if key.blank? && label.present?
  end
end
