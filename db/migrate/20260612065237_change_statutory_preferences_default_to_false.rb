class ChangeStatutoryPreferencesDefaultToFalse < ActiveRecord::Migration[8.1]
  def change
    change_column_default :employees, :apply_sss,  from: true, to: false
    change_column_default :employees, :apply_phic, from: true, to: false
    change_column_default :employees, :apply_hdmf, from: true, to: false

    # Flip all existing employees off too.
    Employee.update_all(apply_sss: false, apply_phic: false, apply_hdmf: false)
  end
end
