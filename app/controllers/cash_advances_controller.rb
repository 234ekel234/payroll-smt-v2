class CashAdvancesController < ApplicationController
  before_action :require_staff
  before_action :set_cash_advance, only: %i[edit update cancel destroy pause resume skip]

  def create
    @cash_advance = CashAdvance.new(cash_advance_params)
    if @cash_advance.save
      redirect_back fallback_location: employees_path, notice: "Cash advance recorded."
    else
      redirect_back fallback_location: employees_path,
                    alert: @cash_advance.errors.full_messages.to_sentence
    end
  end

  def edit
    redirect_to employee_path(@cash_advance.employee), alert: "Only active cash advances can be edited." unless @cash_advance.active?
  end

  def update
    return redirect_to employee_path(@cash_advance.employee), alert: "Only active cash advances can be edited." unless @cash_advance.active?

    attrs = cash_advance_edit_params
    # Keep the balance in step with the principal only while nothing has been
    # collected yet; once installments exist, the balance is driven by the ledger.
    attrs[:balance] = attrs[:principal] if attrs[:principal].present? && !@cash_advance.payments.exists?

    if @cash_advance.update(attrs)
      redirect_to employee_path(@cash_advance.employee), notice: "Cash advance updated."
    else
      render :edit, status: :unprocessable_entity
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

  # Installment amount and description are always editable while active; the
  # principal only while nothing has been collected yet (to avoid desyncing the
  # balance from the payment ledger).
  def cash_advance_edit_params
    permitted = %i[installment_amount description notes]
    permitted << :principal unless @cash_advance.payments.exists?
    params.require(:cash_advance).permit(*permitted)
  end
end
