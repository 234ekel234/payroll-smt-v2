class CashAdvance < ApplicationRecord
  has_paper_trail

  belongs_to :employee
  has_many :payments, class_name: "CashAdvancePayment", dependent: :destroy

  # active   - still being repaid
  # paid_off - balance reached zero
  # cancelled- written off / voided
  enum :status, { active: 0, paid_off: 1, cancelled: 2 }, default: :active

  validates :principal, :installment_amount, numericality: { greater_than: 0 }
  validates :balance, numericality: { greater_than_or_equal_to: 0 }

  before_validation :default_balance, on: :create

  def amount_paid
    principal.to_f - balance.to_f
  end

  def percent_paid
    return 0 if principal.to_f.zero?
    ((amount_paid / principal.to_f) * 100).round
  end

  # The installment to take on the next payroll (capped at the remaining balance).
  def next_installment
    [ installment_amount.to_f, balance.to_f ].min
  end

  private

  def default_balance
    self.balance = principal if balance.nil?
  end
end
