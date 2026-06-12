class AddCategoryToPayrollDeductions < ActiveRecord::Migration[8.1]
  def change
    # Phase 1 (Expand): additive only. `category` is left nullable so existing
    # rows are untouched; it is backfilled in Phase 2 and made authoritative in Phase 3.
    add_column :payroll_deductions, :category, :integer
    add_column :payroll_deductions, :label, :string
    add_column :payroll_deductions, :position, :integer, default: 0, null: false

    add_index :payroll_deductions, [ :payroll_id, :category ]
  end
end
