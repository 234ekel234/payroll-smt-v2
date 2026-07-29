class EmployeesController < ApplicationController
  before_action :require_staff, only: %i[new create edit update destroy restore bulk_update]
  before_action :set_employee, only: %i[show edit update destroy restore]

  # GET /employees
  def index
    # 1. Start with all employees and "Eager Load" shifts to prevent N+1 queries
    #    Archived employees are hidden unless explicitly asked for.
    @status = %w[active archived all].include?(params[:status]) ? params[:status] : "active"
    @employees = Employee.includes(:shift)
    @employees = @employees.public_send(@status) unless @status == "all"

    # 2. Filter by Name or ID (Case-insensitive search)
    if params[:query].present?
      @employees = @employees.where(
        "name ILIKE :search OR person_id ILIKE :search",
        search: "%#{params[:query]}%"
      )
    end

    # 3. Filter by Company
    if params[:company].present?
      @employees = @employees.where(company: params[:company])
    end

    # 4. Final Sorting
    @employees = @employees.order(:name)
    @companies = Employee.distinct.pluck(:company).compact.sort
  end

  # GET /employees/1
  def show
    @payrolls = @employee.payrolls.order(start_date: :desc, created_at: :desc)
    @pending_deductions = @employee.pending_deductions.order(created_at: :desc)
    @cash_advances = @employee.cash_advances.order(created_at: :desc)
    @employee_deductions = @employee.employee_deductions.includes(:deduction).order("deductions.name")
    assigned_ids = @employee_deductions.map(&:deduction_id)
    @available_deductions = Deduction.active.where.not(id: assigned_ids).order(:name)
  end

  # GET /employees/new
  def new
    @employee = Employee.new
  end

  # GET /employees/1/edit
  def edit
  end

  # POST /employees
  def create
    @employee = Employee.new(employee_params)

    respond_to do |format|
      if @employee.save
        format.html { redirect_to @employee, notice: "Employee was successfully created." }
        format.json { render :show, status: :created, location: @employee }
      else
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: @employee.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /employees/1
  def update
    respond_to do |format|
      if @employee.update(employee_params)
        format.html do
          redirect_to @employee,
                      notice: "Employee was successfully updated.",
                      status: :see_other
        end
        format.json { render :show, status: :ok, location: @employee }
      else
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: @employee.errors, status: :unprocessable_entity }
      end
    end
  end
  def bulk_update
    @employees = Employee.where(id: params[:employee_ids])

    # Only build a hash of attributes that were actually selected
    updates = {}
    updates[:shift_id] = params[:shift_id] if params[:shift_id].present?
    updates[:company]  = params[:company]  if params[:company].present?

    if @employees.any? && updates.any?
      @employees.update_all(updates)
      redirect_to employees_path, notice: "Successfully updated #{@employees.count} employees."
    else
      redirect_to employees_path, alert: "No employees or changes selected."
    end
  end
  # DELETE /employees/1
  # Archives rather than destroys. A hard delete cascades (dependent: :destroy)
  # through payrolls, DTRs, and the cash-advance ledger — payroll history must
  # survive an employee leaving.
  def destroy
    respond_to do |format|
      if @employee.update(active: false)
        format.html do
          redirect_to employees_path,
                      notice: "#{@employee.name} was archived. They're excluded from new payrolls; all history is kept.",
                      status: :see_other
        end
        format.json { head :no_content }
      else
        format.html { redirect_to @employee, alert: "Could not archive #{@employee.name}.", status: :see_other }
        format.json { render json: @employee.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH /employees/1/restore
  def restore
    respond_to do |format|
      if @employee.update(active: true)
        format.html { redirect_to @employee, notice: "#{@employee.name} was restored to active.", status: :see_other }
        format.json { head :no_content }
      else
        format.html { redirect_to @employee, alert: "Could not restore #{@employee.name}.", status: :see_other }
        format.json { render json: @employee.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH /employees/:id/statutory
  # Toggles SSS/PhilHealth/Pag-IBIG preferences for a single employee.
  # Called inline from the Deductions Worksheet — redirects back.
  def update_statutory
    employee = Employee.find(params[:id])
    employee.update!(statutory_params)
    respond_to do |format|
      format.html { redirect_back fallback_location: deductions_worksheet_path }
      format.any  { head :no_content }
    end
  end

  private

  def set_employee
    @employee = Employee.find(params[:id])
  end

  def employee_params
    params.require(:employee).permit(
      :name,
      :person_id,
      :company,
      :status_of_employment,
      :schedule,
      :basic_rate,
      :allowance_per_day,
      :payment_method,
      :active,            # Added to support employment status toggles
      :sss_number,        # Government IDs (informational; surfaced on payslips)
      :philhealth_number,
      :pagibig_number,
      :tin,
      :shift_id,          # CRITICAL: Allows saving the Shift template selection
      :shift_start,       # Kept for individual overrides
      :shift_end,
      :break_start,
      :break_end,
      work_days: []
    )
  end

  def statutory_params
    params.require(:employee).permit(:apply_sss, :apply_phic, :apply_hdmf)
  end
end
