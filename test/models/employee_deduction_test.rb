require "test_helper"

class EmployeeDeductionTest < ActiveSupport::TestCase
  setup do
    @employee = Employee.create!(name: "Std Test", person_id: "ED-#{SecureRandom.hex(3)}",
                                 basic_rate: 600, work_days: %w[Monday Tuesday Wednesday Thursday Friday])
    @fixed = Deduction.create!(name: "Uniform Loan", amount: 500, amount_type: :fixed, category_kind: :standard, active: true)
    @percent = Deduction.create!(name: "Association Dues", amount: 2, amount_type: :percentage, category_kind: :standard, active: true)
  end

  def build_payroll(gross: 10_000)
    Payroll.create!(employee: @employee, start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 15),
                    gross_pay: gross, net_pay: gross, status: "draft")
  end

  # --- amount_for ---

  test "per-employee override amount wins" do
    ed = EmployeeDeduction.create!(employee: @employee, deduction: @fixed, amount: 350)
    assert_equal 350.0, ed.amount_for(10_000)
  end

  test "falls back to catalog fixed amount when no override" do
    ed = EmployeeDeduction.create!(employee: @employee, deduction: @fixed)
    assert_equal 500.0, ed.amount_for(10_000)
  end

  test "percentage catalog deduction computes against gross" do
    ed = EmployeeDeduction.create!(employee: @employee, deduction: @percent)
    assert_equal 200.0, ed.amount_for(10_000) # 2% of 10,000
  end

  # --- auto-applied at generation ---

  test "active standing deductions are applied to a generated payroll" do
    EmployeeDeduction.create!(employee: @employee, deduction: @fixed, amount: 500)
    EmployeeDeduction.create!(employee: @employee, deduction: @percent) # 2% of gross

    payroll = build_payroll(gross: 10_000)
    payroll.apply_all_deductions

    assert_equal 700.0, payroll.total_deductions # 500 + 200
    assert_equal 9_300.0, payroll.net_pay
    assert_equal "Recurring Deduction", payroll.payroll_deductions.find_by(deduction: @fixed).note
  end

  test "inactive standing deductions are skipped" do
    EmployeeDeduction.create!(employee: @employee, deduction: @fixed, amount: 500, active: false)
    payroll = build_payroll
    payroll.apply_all_deductions
    assert_equal 0.0, payroll.total_deductions
  end

  test "a standing deduction is not double-applied when also selected for the run" do
    EmployeeDeduction.create!(employee: @employee, deduction: @fixed, amount: 500)
    payroll = build_payroll
    payroll.apply_all_deductions(standard_ids: [ @fixed.id ])
    assert_equal 1, payroll.payroll_deductions.where(deduction: @fixed).count
    assert_equal 500.0, payroll.total_deductions
  end

  # --- validations ---

  test "the same deduction can't be assigned twice to one employee" do
    EmployeeDeduction.create!(employee: @employee, deduction: @fixed, amount: 500)
    dup = EmployeeDeduction.new(employee: @employee, deduction: @fixed, amount: 100)
    assert_not dup.valid?
  end
end
