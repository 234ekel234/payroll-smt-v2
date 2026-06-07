# Shared enum value maps for the unified deductions system (see DEDUCTIONS_MIGRATION.md).
# Both Deduction (template) and PayrollDeduction (snapshot) use the same category values
# so they stay in sync. Integer values are stable — never renumber existing keys.
module DeductionCategories
  CATEGORIES = {
    statutory: 0,        # SSS / PHIC / HDMF government contributions (computed)
    government_loan: 1,  # SSS Loan, HDMF Loan
    cash_advance: 2,     # Cash advances
    goods: 3,            # Rice, materials, groceries
    adjustment: 4,       # Late / undertime, overpayment
    standard: 5          # Generic manual master deductions (default)
  }.freeze

  # Identifies which statutory contribution a record represents.
  STATUTORY_KINDS = {
    none: 0,
    sss: 1,
    phic: 2,
    hdmf: 3
  }.freeze
end
