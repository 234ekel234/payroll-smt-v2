class AddRoleToUsers < ActiveRecord::Migration[8.1]
  def change
    # 0=viewer (read-only, default), 1=hr (operations), 2=admin (full + users + settings)
    add_column :users, :role, :integer, default: 0, null: false
  end
end
