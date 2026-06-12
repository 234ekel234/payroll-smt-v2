class EmployeeDeductionsController < ApplicationController
  before_action :require_staff
  before_action :set_employee_deduction, only: %i[update destroy]

  def create
    @employee_deduction = EmployeeDeduction.new(create_params)
    if @employee_deduction.save
      redirect_back fallback_location: employees_path, notice: "Standing deduction added."
    else
      redirect_back fallback_location: employees_path,
                    alert: @employee_deduction.errors.full_messages.to_sentence
    end
  end

  def update
    if @employee_deduction.update(update_params)
      redirect_back fallback_location: employees_path, notice: "Standing deduction updated."
    else
      redirect_back fallback_location: employees_path,
                    alert: @employee_deduction.errors.full_messages.to_sentence
    end
  end

  def destroy
    @employee_deduction.destroy
    redirect_back fallback_location: employees_path, notice: "Standing deduction removed."
  end

  private

  def set_employee_deduction
    @employee_deduction = EmployeeDeduction.find(params[:id])
  end

  def create_params
    params.require(:employee_deduction).permit(:employee_id, :deduction_id, :amount, :active)
  end

  # employee/deduction pairing is fixed once created; only the amount/active change.
  def update_params
    params.require(:employee_deduction).permit(:amount, :active)
  end
end
