class DeductionWorksheetsController < ApplicationController
  before_action :require_staff

  # GET /deductions_worksheet
  def show
    @start_date = params[:start_date].presence&.to_date || Date.today.beginning_of_month
    @end_date   = params[:end_date].presence&.to_date || Date.today.end_of_month
    @companies_list = Employee.where.not(company: [ nil, "" ]).distinct.pluck(:company).sort
    @selected_companies = Array(params[:companies]).reject(&:blank?)
    # Default to all on when first visiting (no params yet); explicit "0" turns one off.
    fresh = !params.key?(:start_date)
    @apply_sss = fresh || params[:apply_sss] == "1"
    @apply_ph  = fresh || params[:apply_ph]  == "1"
    @apply_pi  = fresh || params[:apply_pi]  == "1"

    employees = filtered_employees.includes(:employee_deductions, :pending_deductions, :cash_advances, employee_deductions: :deduction)

    @rows = employees.map { |employee| build_row(employee) }
    @grouped = @rows.group_by { |row| row[:employee].company.presence || "Unassigned" }
                    .sort_by { |company, _| company.to_s.downcase }

    @catalog_deductions = Deduction.active.where.not(category_kind: :statutory).order(:name)
  end

  # DELETE /deductions_worksheet/reset
  # Destroys all pending (not yet applied) one-off deductions for every employee
  # in the current company filter. Standing deductions and cash advances are untouched.
  def reset
    @selected_companies = Array(params[:companies]).reject(&:blank?)
    employee_ids = filtered_employees.pluck(:id)

    count = PendingDeduction.pending.where(employee_id: employee_ids).destroy_all.size

    redirect_to deductions_worksheet_path(
      start_date: params[:start_date],
      end_date: params[:end_date],
      companies: @selected_companies,
      apply_sss: params[:apply_sss],
      apply_ph:  params[:apply_ph],
      apply_pi:  params[:apply_pi]
    ), notice: "Cleared #{count} pending one-off #{'deduction'.pluralize(count)}."
  end

  private

  def filtered_employees
    scope = Employee.where(active: true)
    scope = scope.where(company: @selected_companies) if @selected_companies&.any?
    scope.order(:company, :name)
  end

  def build_row(employee)
    items = standing_items(employee) + pending_items(employee) + advance_items(employee)
    {
      employee: employee,
      items: items,
      fixed_total: items.sum { |i| i[:amount].to_f },
      has_variable: items.any? { |i| i[:amount].nil? }
    }
  end

  def standing_items(employee)
    employee.employee_deductions.select(&:active).map do |ed|
      deduction = ed.deduction
      if ed.amount.present?
        { label: deduction.name, amount: ed.amount.to_f, kind: "Standing" }
      elsif deduction.fixed?
        { label: deduction.name, amount: deduction.amount.to_f, kind: "Standing" }
      else
        { label: deduction.name, amount: nil, note: "#{deduction.amount}% of gross", kind: "Standing" }
      end
    end
  end

  def pending_items(employee)
    employee.pending_deductions.select(&:pending?).map do |pd|
      { label: pd.description, amount: pd.amount.to_f, kind: "One-off", pending_id: pd.id }
    end
  end

  def advance_items(employee)
    employee.cash_advances.select(&:active?).map do |ca|
      label = [ "Cash Advance", ca.description.presence ].compact.join(": ")
      { label: label, amount: ca.next_installment.to_f, kind: "Installment" }
    end
  end
end
