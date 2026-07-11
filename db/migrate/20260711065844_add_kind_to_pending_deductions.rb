class AddKindToPendingDeductions < ActiveRecord::Migration[8.1]
  def change
    # 0 = deduction (subtracts from pay), 1 = reimbursement (adds to pay).
    add_column :pending_deductions, :kind, :integer, default: 0, null: false
  end
end
