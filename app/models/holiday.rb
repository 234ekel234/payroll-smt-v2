class Holiday < ApplicationRecord
  validates :name, :date, :holiday_type, presence: true
  validates :date, uniqueness: { message: "already has a holiday" }

  # before_VALIDATION, not before_save: the callback runs after validation on the
  # save path, so the form's own options ("Regular", "Special Non-Working") were
  # rejected by the inclusion check below and no holiday could be created or
  # edited at all. Normalizing first makes the stored value canonically lowercase,
  # which is what PayrollGenerator#absent_holiday_pay queries for.
  before_validation :normalize_holiday_type

  TYPES = [ "regular", "special non-working" ].freeze

  validates :holiday_type, inclusion: { in: TYPES }

  private

  def normalize_holiday_type
    self.holiday_type = holiday_type.to_s.downcase.strip
  end
end
