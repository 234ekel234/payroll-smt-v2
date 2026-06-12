class AddStatutoryPreferencesToEmployees < ActiveRecord::Migration[8.1]
  def change
    add_column :employees, :apply_sss,  :boolean, null: false, default: true
    add_column :employees, :apply_phic, :boolean, null: false, default: true
    add_column :employees, :apply_hdmf, :boolean, null: false, default: true
  end
end
