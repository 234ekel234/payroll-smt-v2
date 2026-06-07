class DashboardController < ApplicationController
  def index
    @year = (params[:year].presence || Date.current.year).to_i
    range = Date.new(@year, 1, 1)..Date.new(@year, 12, 31)
    year_payrolls = Payroll.where(start_date: range)

    # --- KPI numbers ---
    @active_employees   = Employee.where(active: true).count
    @company_count      = Employee.where.not(company: [ nil, "" ]).distinct.count(:company)
    @payslip_count      = year_payrolls.count
    @net_total          = year_payrolls.sum(:net_pay).to_f
    @pending_count      = PendingDeduction.pending.count
    @advance_balance    = CashAdvance.active.sum(:balance).to_f

    # --- Per-company breakdown (for the selected year) ---
    emp_counts = Employee.where.not(company: [ nil, "" ]).group(:company).count
    grouped    = year_payrolls.joins(:employee)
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

    # --- Panels ---
    @recent_payrolls = Payroll.includes(:employee).order(created_at: :desc).limit(8)
    @open_pending    = PendingDeduction.pending.includes(:employee).order(created_at: :desc).limit(6)
    @active_advances = CashAdvance.active.includes(:employee).order(created_at: :desc).limit(6)
    @upcoming_holidays = Holiday.where(date: Date.current..).order(:date).limit(6)

    if current_user&.admin?
      @recent_versions = PaperTrail::Version.order(created_at: :desc).limit(8)
      ids = @recent_versions.map(&:whodunnit).compact.uniq
      @actors = User.where(id: ids).index_by { |u| u.id.to_s }
    end
  end
end
