class CashAdvancePayment < ApplicationRecord
  belongs_to :cash_advance
  belongs_to :payroll

  validates :amount, numericality: { greater_than: 0 }
end
