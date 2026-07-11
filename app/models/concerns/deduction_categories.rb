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
    standard: 5,         # Generic manual master deductions (default)
    reimbursement: 6     # Additions to pay (refunds) — NOT a deduction; added at net
  }.freeze

  # Identifies which statutory contribution a record represents.
  STATUTORY_KINDS = {
    none: 0,
    sss: 1,
    phic: 2,
    hdmf: 3
  }.freeze

  # Maps each legacy hardcoded Payroll column to the line item it materializes into.
  # Single source of truth for both Payroll#sync_column_deductions! and the
  # deductions:backfill rake task (see DEDUCTIONS_MIGRATION.md).
  COLUMN_MAP = {
    sss_amount:          { category: :statutory,      label: "SSS",          statutory_kind: :sss },
    phic_amount:         { category: :statutory,      label: "PHIC",         statutory_kind: :phic },
    hdmf_amount:         { category: :statutory,      label: "HDMF",         statutory_kind: :hdmf },
    sss_loan:            { category: :government_loan, label: "SSS Loan" },
    hdmf_loan:           { category: :government_loan, label: "HDMF Loan" },
    cash_advance:        { category: :cash_advance,    label: "Cash Advance" },
    rice_deduction:      { category: :goods,           label: "Rice" },
    materials_deduction: { category: :goods,           label: "Materials" },
    groceries_deduction: { category: :goods,           label: "Groceries" },
    late_ut_amount:      { category: :adjustment,      label: "Late / UT" },
    overpayment:         { category: :adjustment,      label: "Overpayment" }
  }.freeze

  # The categories that are materialized from amount fields (rebuilt on recompute).
  COLUMN_BACKED_CATEGORIES = %i[statutory government_loan cash_advance goods adjustment].freeze

  # Display order for the amount-field line items (label => position).
  LABEL_POSITIONS = COLUMN_MAP.values.each_with_index.to_h { |meta, i| [ meta[:label], 101 + i ] }.freeze
end
