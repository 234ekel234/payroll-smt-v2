class CreateCashAdvancePayments < ActiveRecord::Migration[8.1]
  def change
    create_table :cash_advance_payments do |t|
      t.references :cash_advance, null: false, foreign_key: true
      t.references :payroll, null: false, foreign_key: true
      t.decimal :amount, precision: 12, scale: 2, null: false

      t.timestamps
    end
    # One installment record per cash advance per payroll (idempotent re-generation).
    add_index :cash_advance_payments, [ :cash_advance_id, :payroll_id ], unique: true
  end
end
