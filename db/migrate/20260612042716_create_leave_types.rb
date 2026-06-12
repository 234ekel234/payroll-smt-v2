class CreateLeaveTypes < ActiveRecord::Migration[8.1]
  def change
    create_table :leave_types do |t|
      t.string :name, null: false
      t.string :code, null: false
      t.boolean :paid, null: false, default: true
      t.boolean :requires_approval, null: false, default: true
      t.decimal :default_annual_credits, precision: 5, scale: 2, null: false, default: 0
      t.string :color, null: false, default: "secondary"
      t.boolean :active, null: false, default: true
      t.text :description

      t.timestamps
    end

    add_index :leave_types, "lower(code)", unique: true, name: "index_leave_types_on_lower_code"
  end
end
