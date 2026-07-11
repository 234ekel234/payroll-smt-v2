class CashAdvancesController < ApplicationController
  before_action :require_staff
  before_action :set_cash_advance, only: %i[cancel destroy pause resume skip]

  def create
    @cash_advance = CashAdvance.new(cash_advance_params)
    if @cash_advance.save
      redirect_back fallback_location: employees_path, notice: "Cash advance recorded."
    else
      redirect_back fallback_location: employees_path,
                    alert: @cash_advance.errors.full_messages.to_sentence
    end
  end

  def cancel
    @cash_advance.cancelled!
    redirect_back fallback_location: employees_path, notice: "Cash advance cancelled (no further installments)."
  end

  def pause
    @cash_advance.update!(paused: true)
    redirect_back fallback_location: employees_path, notice: "Cash advance paused — no installments until resumed."
  end

  def resume
    @cash_advance.update!(paused: false)
    redirect_back fallback_location: employees_path, notice: "Cash advance resumed."
  end

  def skip
    @cash_advance.update!(skip_next: true)
    redirect_back fallback_location: employees_path, notice: "The next installment will be skipped."
  end

  def destroy
    if @cash_advance.payments.exists?
      redirect_back fallback_location: employees_path,
                    alert: "Has installment history — cancel it instead of deleting."
    else
      @cash_advance.destroy
      redirect_back fallback_location: employees_path, notice: "Cash advance removed."
    end
  end

  private

  def set_cash_advance
    @cash_advance = CashAdvance.find(params[:id])
  end

  def cash_advance_params
    params.require(:cash_advance).permit(:employee_id, :description, :principal, :installment_amount, :notes)
  end
end
