class DashboardController < ApplicationController
  CATEGORY_LABELS = {
    "statutory" => "Statutory (SSS / PHIC / HDMF)",
    "government_loan" => "Government Loans",
    "cash_advance" => "Cash Advances",
    "goods" => "Goods (Rice / Materials / Groceries)",
    "adjustment" => "Adjustments (Late / UT / Overpayment)",
    "standard" => "Other / Standard"
  }.freeze
  CATEGORY_COLORS = {
    "statutory" => "#4f46e5", "government_loan" => "#0ea5e9", "cash_advance" => "#f59e0b",
    "goods" => "#10b981", "adjustment" => "#ef4444", "standard" => "#64748b"
  }.freeze

  def index
    # --- Filters ---
    @companies  = Employee.where.not(company: [ nil, "" ]).distinct.pluck(:company).sort
    @company    = params[:company].presence
    @company    = nil unless @company.nil? || @companies.include?(@company)
    @start_date = parse_date(params[:start_date]) || Date.current.beginning_of_year
    @end_date   = parse_date(params[:end_date]) || Date.current.end_of_year
    @start_date, @end_date = @end_date, @start_date if @start_date > @end_date
    @status     = params[:status].presence_in(%w[draft processed])
    @range_label = "#{@start_date.strftime('%b %d, %Y')} – #{@end_date.strftime('%b %d, %Y')}"

    # --- Scoped payroll set (range + company + status) ---
    payrolls = Payroll.where(start_date: @start_date..@end_date)
    payrolls = payrolls.where(employee_id: company_employee_ids) if @company
    payrolls = payrolls.where(status: @status) if @status

    emp_scope = Employee.where.not(company: [ nil, "" ])
    emp_scope = emp_scope.where(company: @company) if @company

    # --- KPI numbers ---
    @active_employees = emp_scope.where(active: true).count
    @company_count    = @company ? 1 : @companies.size
    @payslip_count    = payrolls.count
    @net_total        = payrolls.sum(:net_pay).to_f
    @pending_count    = scoped_pending.count
    @advance_balance  = scoped_advances.sum(:balance).to_f

    # --- Per-company breakdown (respects range/status; company filter narrows rows) ---
    emp_counts = emp_scope.group(:company).count
    grouped    = payrolls.joins(:employee)
    pay_counts = grouped.group("employees.company").count
    gross_by   = grouped.group("employees.company").sum(:gross_pay)
    ded_by     = grouped.group("employees.company").sum(:total_deductions)
    net_by     = grouped.group("employees.company").sum(:net_pay)

    @company_rows = emp_counts.keys.sort.map do |company|
      {
        company: company,
        employees: emp_counts[company].to_i,
        payslips: pay_counts[company].to_i,
        gross: gross_by[company].to_f,
        deductions: ded_by[company].to_f,
        net: net_by[company].to_f
      }
    end

    # --- Deductions breakdown by category ---
    pd = PayrollDeduction.joins(payroll: :employee).where(payrolls: { start_date: @start_date..@end_date })
    pd = pd.where(employees: { company: @company }) if @company
    pd = pd.where(payrolls: { status: @status }) if @status
    raw = pd.group(:category).sum(:amount)
    cat_names = PayrollDeduction.categories.invert
    @deduction_total = raw.values.sum.to_f
    @deduction_breakdown = raw.map { |key, amt|
      name = key.is_a?(Integer) ? cat_names[key] : key.to_s
      { label: CATEGORY_LABELS[name] || name.to_s.titleize, amount: amt.to_f, color: CATEGORY_COLORS[name] || "#64748b" }
    }.select { |r| r[:amount] > 0 }.sort_by { |r| -r[:amount] }

    # --- Panels (scoped to the same filters) ---
    @recent_payrolls   = payrolls.includes(:employee).order(created_at: :desc).limit(8)
    @open_pending      = scoped_pending.includes(:employee).order(created_at: :desc).limit(6)
    @active_advances   = scoped_advances.includes(:employee).order(created_at: :desc).limit(6)
    @upcoming_holidays = Holiday.where(date: Date.current..).order(:date).limit(6)

    if current_user&.admin?
      @recent_versions = PaperTrail::Version.order(created_at: :desc).limit(8)
      ids = @recent_versions.map(&:whodunnit).compact.uniq
      @actors = User.where(id: ids).index_by { |u| u.id.to_s }
    end
  end

  private

  def company_employee_ids
    Employee.where(company: @company).select(:id)
  end

  # Pending deductions / cash advances are current-state (not period-bound),
  # but still honor the company filter.
  def scoped_pending
    scope = PendingDeduction.pending
    @company ? scope.where(employee_id: company_employee_ids) : scope
  end

  def scoped_advances
    scope = CashAdvance.active
    @company ? scope.where(employee_id: company_employee_ids) : scope
  end

  def parse_date(value)
    Date.parse(value) if value.present?
  rescue ArgumentError
    nil
  end
end
