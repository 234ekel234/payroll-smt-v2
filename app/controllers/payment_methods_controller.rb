class PaymentMethodsController < ApplicationController
  before_action :require_admin, only: %i[new create edit update destroy]
  before_action :set_payment_method, only: %i[edit update destroy]

  # GET /payment_methods
  def index
    @payment_methods = PaymentMethod.ordered
  end

  # GET /payment_methods/new
  def new
    @payment_method = PaymentMethod.new
  end

  # GET /payment_methods/1/edit
  def edit
  end

  # POST /payment_methods
  def create
    @payment_method = PaymentMethod.new(payment_method_params)

    if @payment_method.save
      redirect_to payment_methods_path, notice: "Payment method was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # PATCH/PUT /payment_methods/1
  def update
    if @payment_method.update(payment_method_params)
      redirect_to payment_methods_path, notice: "Payment method was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # DELETE /payment_methods/1
  def destroy
    if @payment_method.in_use?
      redirect_to payment_methods_path,
                  alert: "Can't delete “#{@payment_method.label}” — #{@payment_method.employees_count} employee(s) still use it. Reassign them first, or set it inactive.",
                  status: :see_other
    else
      @payment_method.destroy!
      redirect_to payment_methods_path, notice: "Payment method was successfully deleted.", status: :see_other
    end
  end

  private

  def set_payment_method
    @payment_method = PaymentMethod.find(params.expect(:id))
  end

  # `key` is intentionally not permitted — it is derived once from the label at
  # creation and must stay stable so employee references remain valid.
  def payment_method_params
    params.expect(payment_method: [ :label, :icon, :color, :active, :position ])
  end
end
