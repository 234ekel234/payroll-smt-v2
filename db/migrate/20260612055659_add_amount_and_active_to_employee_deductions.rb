class AddAmountAndActiveToEmployeeDeductions < ActiveRecord::Migration[8.1]
  def change
    # Per-employee override amount (nil = use the catalog Deduction's amount).
    add_column :employee_deductions, :amount, :decimal, precision: 12, scale: 2
    # Toggle a standing deduction off without deleting it.
    add_column :employee_deductions, :active, :boolean, null: false, default: true

    # One standing assignment per employee+deduction.
    add_index :employee_deductions, [ :employee_id, :deduction_id ], unique: true,
              name: "index_employee_deductions_on_employee_and_deduction"
  end
end
