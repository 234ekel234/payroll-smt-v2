class AddBrandColorToCompanies < ActiveRecord::Migration[8.1]
  def change
    add_column :companies, :brand_color, :string
  end
end
