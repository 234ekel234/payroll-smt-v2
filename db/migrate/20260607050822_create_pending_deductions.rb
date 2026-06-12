class CreatePendingDeductions < ActiveRecord::Migration[8.1]
  def change
    create_table :pending_deductions do |t|
      t.references :employee, null: false, foreign_key: true
      t.string :description, null: false
      t.decimal :amount, precision: 12, scale: 2, null: false
      t.integer :status, default: 0, null: false # 0=pending, 1=applied, 2=cancelled
      t.references :payroll, foreign_key: true # set when applied
      t.text :notes

      t.timestamps
    end
    add_index :pending_deductions, [ :employee_id, :status ]
  end
end
