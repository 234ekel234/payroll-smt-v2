class LeaveType < ApplicationRecord
  # Audit trail (who changed what, when)
  has_paper_trail

  # Bootstrap contextual colors usable for the leave-type badge.
  COLORS = %w[primary secondary success danger warning info dark].freeze

  # --- Validations ---
  validates :name, presence: true
  validates :code, presence: true, uniqueness: { case_sensitive: false }
  validates :default_annual_credits,
            numericality: { greater_than_or_equal_to: 0 }
  validates :color, inclusion: { in: COLORS }

  # --- Normalization ---
  before_validation :normalize_code

  # --- Scopes ---
  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(active: :desc, name: :asc) }

  private

  def normalize_code
    self.code = code.to_s.strip.upcase.presence
  end
end
