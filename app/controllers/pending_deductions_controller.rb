class PendingDeductionsController < ApplicationController
  before_action :require_staff
  before_action :set_pending_deduction, only: %i[cancel destroy]

  def create
    @pending_deduction = PendingDeduction.new(pending_deduction_params)
    if @pending_deduction.save
      redirect_back fallback_location: employees_path, notice: "Pending deduction added."
    else
      redirect_back fallback_location: employees_path,
                    alert: @pending_deduction.errors.full_messages.to_sentence
    end
  end

  def cancel
    if @pending_deduction.applied?
      redirect_back fallback_location: employees_path, alert: "Already applied to a payroll — can't cancel."
    else
      @pending_deduction.cancelled!
      redirect_back fallback_location: employees_path, notice: "Pending deduction cancelled."
    end
  end

  def destroy
    if @pending_deduction.applied?
      redirect_back fallback_location: employees_path, alert: "Already applied to a payroll — can't remove."
    else
      @pending_deduction.destroy
      redirect_back fallback_location: employees_path, notice: "Pending deduction removed."
    end
  end

  private

  def set_pending_deduction
    @pending_deduction = PendingDeduction.find(params[:id])
  end

  def pending_deduction_params
    params.require(:pending_deduction).permit(:employee_id, :description, :amount, :notes, :kind)
  end
end
