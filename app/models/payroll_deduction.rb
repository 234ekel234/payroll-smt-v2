class PayrollDeduction < ApplicationRecord
  belongs_to :payroll
  # This is the "source" Rails is looking for
  belongs_to :deduction, optional: true

  # Phase 1: `category` is nullable until Phase 2 backfill. Scopes/grouping for
  # the unified deductions system (see DEDUCTIONS_MIGRATION.md).
  enum :category, DeductionCategories::CATEGORIES
end
