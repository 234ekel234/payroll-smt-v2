class DropDeductionColumnsFromPayrolls < ActiveRecord::Migration[8.1]
  # Phase 5 (Contract): deductions now live entirely in payroll_deductions line
  # items (see DEDUCTIONS_MIGRATION.md). These hardcoded columns are no longer
  # read or written. total_deductions, net_pay and gross_pay are kept.
  COLUMNS = {
    sss_amount:          :decimal,
    phic_amount:         :decimal,
    hdmf_amount:         :decimal,
    sss_loan:            :decimal,
    hdmf_loan:           :decimal,
    cash_advance:        :decimal,
    rice_deduction:      :decimal,
    materials_deduction: :decimal,
    groceries_deduction: :decimal,
    late_ut_amount:      :decimal,
    overpayment:         :decimal
  }.freeze

  def up
    COLUMNS.each_key { |col| remove_column :payrolls, col }
  end

  def down
    COLUMNS.each do |col, type|
      next if column_exists?(:payrolls, col)

      if col == :overpayment
        add_column :payrolls, col, type, precision: 12, scale: 2, default: "0.0"
      else
        add_column :payrolls, col, type
      end
    end
  end
end
