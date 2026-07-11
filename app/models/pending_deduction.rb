class PendingDeduction < ApplicationRecord
  has_paper_trail

  belongs_to :employee
  belongs_to :payroll, optional: true

  # pending  - entered, not yet applied to a payroll
  # applied  - included on a generated payroll (payroll_id set)
  # cancelled- voided before being applied
  enum :status, { pending: 0, applied: 1, cancelled: 2 }, default: :pending

  # deduction     - subtracts from pay (default)
  # reimbursement - adds to pay (a refund; applied at net, not part of gross)
  enum :kind, { deduction: 0, reimbursement: 1 }, default: :deduction

  validates :description, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0 }

  scope :for_payroll_application, ->(payroll) {
    where(status: :pending).or(where(payroll_id: payroll.id))
  }
end
