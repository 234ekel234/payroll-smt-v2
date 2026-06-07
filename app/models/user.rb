class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  # Ordered by privilege. Generates viewer?/hr?/admin? predicates.
  enum :role, { viewer: 0, hr: 1, admin: 2 }, default: :viewer

  validates :role, presence: true

  # --- Capability helpers (see Phase B permission matrix) ---

  # Can perform day-to-day operational writes: employees, attendance, payroll,
  # deductions.
  def staff?
    hr? || admin?
  end

  # Can change system configuration (pay multipliers, gov brackets, shifts,
  # holidays) and manage users. Admin only.
  def can_manage_settings?
    admin?
  end
  alias_method :can_manage_users?, :admin?
end
