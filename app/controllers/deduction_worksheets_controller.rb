class DeductionWorksheetsController < ApplicationController
  before_action :require_staff

  # GET /deductions_worksheet
  # Read-only preview of the deductions that will apply to each employee for an
  # upcoming (not-yet-generated) payroll period. Fixed amounts are shown exactly;
  # percentage/statutory items are flagged as computed at generation (they need
  # gross, which only exists once the payroll runs).
  def show
    @start_date = params[:start_date].presence&.to_date || Date.today.beginning_of_month
    @end_date   = params[:end_date].presence&.to_date || Date.today.end_of_month
    @companies_list = Employee.where.not(company: [ nil, "" ]).distinct.pluck(:company).sort
    @selected_companies = Array(params[:companies]).reject(&:blank?)

    scope = Employee.where(active: true)
                    .includes(:employee_deductions, :pending_deductions, :cash_advances, employee_deductions: :deduction)
    scope = scope.where(company: @selected_companies) if @selected_companies.any?
    employees = scope.order(:company, :name)

    @rows = employees.map { |employee| build_row(employee) }
    @grouped = @rows.group_by { |row| row[:employee].company.presence || "Unassigned" }
                    .sort_by { |company, _| company.to_s.downcase }

    # Statutory deductions (SSS/PHIC/HDMF) are always computed at generation — they
    # don't belong in the one-off picker.
    @catalog_deductions = Deduction.active.where.not(category_kind: :statutory).order(:name)
  end

  private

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
