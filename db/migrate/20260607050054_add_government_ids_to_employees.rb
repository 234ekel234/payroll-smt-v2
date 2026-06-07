class AddGovernmentIdsToEmployees < ActiveRecord::Migration[8.1]
  def change
    add_column :employees, :sss_number, :string
    add_column :employees, :philhealth_number, :string
    add_column :employees, :pagibig_number, :string
    add_column :employees, :tin, :string
  end
end
