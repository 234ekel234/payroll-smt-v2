class ReplaceLandbankAtmWithPaymentMethod < ActiveRecord::Migration[8.1]
  def up
    add_column :employees, :payment_method, :string, default: "cash", null: false

    # Backfill: existing Landbank ATM holders keep that method; everyone else is cash.
    execute <<~SQL
      UPDATE employees
      SET payment_method = CASE WHEN landbank_atm = true THEN 'landbank_atm' ELSE 'cash' END
    SQL

    remove_column :employees, :landbank_atm
  end

  def down
    add_column :employees, :landbank_atm, :boolean, default: false, null: false
    execute "UPDATE employees SET landbank_atm = (payment_method = 'landbank_atm')"
    remove_column :employees, :payment_method
  end
end
