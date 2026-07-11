class CreatePaymentMethods < ActiveRecord::Migration[8.1]
  def up
    create_table :payment_methods do |t|
      t.string  :key,   null: false           # stable slug stored on employees.payment_method
      t.string  :label, null: false
      t.string  :icon,  default: "wallet2"
      t.string  :color, default: "text-muted"
      t.boolean :active, default: true, null: false
      t.integer :position, default: 0, null: false
      t.timestamps
    end
    add_index :payment_methods, :key, unique: true

    # Seed the two methods that existing employees already reference so their
    # payment_method values resolve immediately.
    execute <<~SQL
      INSERT INTO payment_methods (key, label, icon, color, active, position, created_at, updated_at) VALUES
        ('cash',         'Cash',         'cash-stack',               'text-muted', true, 0, NOW(), NOW()),
        ('landbank_atm', 'Landbank ATM', 'credit-card-2-front-fill', 'text-info',  true, 1, NOW(), NOW())
    SQL
  end

  def down
    drop_table :payment_methods
  end
end
