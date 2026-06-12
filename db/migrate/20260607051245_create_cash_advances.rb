class CreateCashAdvances < ActiveRecord::Migration[8.1]
  def change
    create_table :cash_advances do |t|
      t.references :employee, null: false, foreign_key: true
      t.string :description
      t.decimal :principal, precision: 12, scale: 2, null: false
      t.decimal :installment_amount, precision: 12, scale: 2, null: false
      t.decimal :balance, precision: 12, scale: 2, null: false
      t.integer :status, default: 0, null: false # 0=active, 1=paid_off, 2=cancelled
      t.text :notes

      t.timestamps
    end
    add_index :cash_advances, [ :employee_id, :status ]
  end
end
