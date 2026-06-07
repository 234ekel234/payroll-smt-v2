class CreateCompanies < ActiveRecord::Migration[8.1]
  def change
    create_table :companies do |t|
      t.string :name, null: false
      t.string :payroll_cutoff
      t.string :bank_name
      t.string :hr_contact
      t.text :notes
      t.boolean :active, default: true, null: false

      t.timestamps
    end
    add_index :companies, :name, unique: true
  end
end
