class EmployeeDeduction < ApplicationRecord
  # A standing (recurring) deduction assigned to an employee. Auto-applied to
  # every generated payroll via Payroll#apply_recurring_deductions.
  belongs_to :employee
  belongs_to :deduction

  scope :active, -> { where(active: true) }

  validates :deduction_id, uniqueness: { scope: :employee_id, message: "is already assigned to this employee" }
  validates :amount, numericality: { greater_than: 0 }, allow_nil: true

  # The amount to deduct for a payroll with the given gross. A per-employee
  # override wins; otherwise fall back to the catalog Deduction (fixed amount,
  # or a percentage of gross).
  def amount_for(gross_pay)
    return amount.to_f if amount.present?

    deduction.calculate_for(gross_pay)
  end
end
