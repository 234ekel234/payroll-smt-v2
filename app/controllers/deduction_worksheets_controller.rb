class DeductionWorksheetsController < ApplicationController
  before_action :require_staff

  # The "Company Specifics" line items from the payroll edit form that make sense
  # as staged one-offs (Cash Advance, Rice, Materials, Groceries, Overpayment).
  # Sourced from the shared COLUMN_MAP so they stay in sync. Statutory items and
  # government loans have their own handling; the auto-computed Late/UT is excluded.
  COMPANY_SPECIFIC_CATEGORIES = %i[cash_advance goods adjustment].freeze

  # GET /deductions_worksheet
  def show
    @start_date = params[:start_date].presence&.to_date || Date.today.beginning_of_month
    @end_date   = params[:end_date].presence&.to_date || Date.today.end_of_month
    @companies_list = Employee.where.not(company: [ nil, "" ]).distinct.pluck(:company).sort
    @selected_companies = Array(params[:companies]).reject(&:blank?)

    employees = filtered_employees.includes(:employee_deductions, :pending_deductions, :cash_advances, employee_deductions: :deduction)

    @rows = employees.map { |employee| build_row(employee) }
    @grouped = @rows.group_by { |row| row[:employee].company.presence || "Unassigned" }
                    .sort_by { |company, _| company.to_s.downcase }

    @catalog_deductions = Deduction.active.where.not(category_kind: :statutory).order(:name)
    @company_specifics = company_specific_labels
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
      end_date:   params[:end_date],
      companies:  @selected_companies
    ), notice: "Cleared #{count} pending one-off #{'deduction'.pluralize(count)}."
  end

  private

  # Fixed company-specific labels (from COLUMN_MAP) offered in the one-off dropdown.
  # Anything already present in the deduction catalog is skipped to avoid duplicates.
  def company_specific_labels
    catalog_names = @catalog_deductions.map { |d| d.name.downcase }
    DeductionCategories::COLUMN_MAP.values
      .select { |meta| COMPANY_SPECIFIC_CATEGORIES.include?(meta[:category]) }
      .map { |meta| meta[:label] }
      .reject { |label| label == "Late / UT" || catalog_names.include?(label.downcase) }
  end

  def filtered_employees
    scope = Employee.where(active: true)
    scope = scope.where(company: @selected_companies) if @selected_companies&.any?
    scope.order(:company, :name)
  end

  def build_row(employee)
    items = standing_items(employee) + pending_items(employee) + advance_items(employee)
    deductions, reimbursements = items.partition { |i| !i[:reimbursement] }
    {
      employee: employee,
      items: items,
      # "Fixed total" is a deductions preview — reimbursements are additions and
      # are surfaced separately, never folded into the deduction total.
      fixed_total: deductions.sum { |i| i[:amount].to_f },
      reimbursement_total: reimbursements.sum { |i| i[:amount].to_f },
      has_variable: deductions.any? { |i| i[:amount].nil? }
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
      {
        label: pd.description,
        amount: pd.amount.to_f,
        kind: "One-off",
        reimbursement: pd.reimbursement?,
        pending_id: pd.id
      }
    end
  end

  def advance_items(employee)
    employee.cash_advances.select(&:active?).map do |ca|
      label = [ "Cash Advance", ca.description.presence ].compact.join(": ")
      { label: label, amount: ca.next_installment.to_f, kind: "Installment" }
    end
  end
end
