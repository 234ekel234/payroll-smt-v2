class PayrollsController < ApplicationController
  # Filters the index remembers between visits. `payroll_ids` (bulk-select) is
  # deliberately excluded — that's a transient selection, not a filter.
  REMEMBERED_FILTERS = %w[start_date end_date companies payment_method].freeze

  before_action :require_staff, only: %i[new create edit update destroy generate]
  before_action :set_payroll, only: %i[show edit update destroy]
  before_action :restore_saved_filters, only: :index
  before_action :set_date_filters, only: %i[index bulk_print download_summary]

  def index
    @payrolls = fetch_filtered_payrolls
    @companies = Employee.distinct.pluck(:company).compact.sort

    respond_to do |format|
      format.html
      format.xlsx { send_summary_excel }
    end
  end

  def show
    @payroll = Payroll.includes(payroll_deductions: :deduction).find(params[:id])

    dtr_ids          = @payroll.daily_time_records.pluck(:id)
    slices           = TimeSlice.where(daily_time_record_id: dtr_ids)
    @slice_holiday_mins  = slices.where(holiday: true).sum(:minutes)
    @slice_rd_mins       = slices.where(rest_day: true, holiday: false).sum(:minutes)
    @slice_ot_mins       = slices.where(overtime: true, holiday: false, rest_day: false).sum(:minutes)
    @slice_reg_mins      = slices.where(overtime: false, holiday: false, rest_day: false, night_diff: false).sum(:minutes)
    @slice_nd_mins       = slices.where(night_diff: true).sum(:minutes)
    @total_clocked_mins  = @payroll.daily_time_records.sum { |d|
      d.clock_out && d.clock_in ? ((d.clock_out - d.clock_in) / 60).to_i : 0
    }
    @late_mins           = DailyTimeRecord.where(id: dtr_ids).sum(:late_minutes)
    @ut_mins             = DailyTimeRecord.where(id: dtr_ids).sum(:undertime_minutes)
    @forgiven_mins       = DailyTimeRecord.where(id: dtr_ids).sum(:late_forgiven_minutes)

    respond_to do |format|
      format.html
      format.pdf do
        html = render_to_string(template: "payrolls/show", layout: "pdf", formats: [ :html ])
        grover = Grover.new(html, format: "A4", print_background: true)
        send_data grover.to_pdf,
                  filename: "Payslip_#{@payroll.employee.name.parameterize}.pdf",
                  type: "application/pdf",
                  disposition: "inline"
      end
    end
  end

  def new
    @payroll = Payroll.new
  end

  def create
    @payroll = Payroll.new(payroll_params)
    if @payroll.save
      @payroll.apply_amount_fields(amount_field_params)
      @payroll.apply_reimbursements(reimbursement_params)
      @payroll.calculate_final_amounts!
      redirect_to @payroll, notice: "Payroll created successfully."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def generate
    start_date = params[:start_date].presence&.to_date || Date.today.beginning_of_month
    end_date   = params[:end_date].presence&.to_date   || Date.today.end_of_month
    selected_companies = params[:companies]

    if selected_companies.blank?
      redirect_to payrolls_path, alert: "Please select at least one company to process." and return
    end

    employees_to_process = Employee.where(active: true, company: selected_companies)

    if params[:payment_method].present?
      employees_to_process = employees_to_process.where(payment_method: params[:payment_method])
    end

    if employees_to_process.empty?
      redirect_to payrolls_path, alert: "No employees match the selected criteria." and return
    end

    generator = PayrollGenerator.new(
      start_date: start_date,
      end_date:   end_date,
      employees:  employees_to_process
    )

    if generator.generate!
      redirect_to payrolls_path(start_date: start_date, end_date: end_date),
                  notice: "Generated payroll for #{employees_to_process.count} employees."
    else
      redirect_to payrolls_path, alert: "Error during batch generation."
    end
  end

  def bulk_print
    @payrolls = fetch_filtered_payrolls

    if @payrolls.empty?
      redirect_to payrolls_path, alert: "No payroll records found for the selected filters." and return
    end

    respond_to do |format|
      format.pdf do
        html = render_to_string(template: "payrolls/bulk_print", layout: "pdf", formats: [ :html ])
        grover = Grover.new(html,
          format: "A4",
          margin: { top: "10mm", bottom: "10mm", left: "10mm", right: "10mm" },
          print_background: true
        )
        send_data grover.to_pdf,
                  filename: "Bulk_Payslips_#{@start_date}.pdf",
                  type: "application/pdf",
                  disposition: "inline"
      end

      format.xlsx do
        selected_companies = Array(params[:companies])

        # 1. Determine which Template File to load.
        # If one company is selected, we try to load its specific .xlsx file.
        # Otherwise, we load the 'default' template file.
        template_key = selected_companies.size == 1 ? selected_companies.first : "default"

        # 2. Initialize the generator.
        # We pass template_key so it knows which FILE to open.
        # The generator will look at each individual payroll record to determine the PRINTED name.
        generator = ExcelPayrollGenerator.new(@payrolls, template_key)
        workbook = generator.generate

        send_data workbook.stream.read,
                  filename: "Bulk_Payslips_#{@start_date}.xlsx",
                  type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
      end
    end
  end

  def download_summary
    @payrolls = fetch_filtered_payrolls
    send_summary_excel
  end

  def update
    if @payroll.update(payroll_params)
      @payroll.apply_amount_fields(amount_field_params)
      @payroll.apply_reimbursements(reimbursement_params)
      @payroll.calculate_final_amounts!
      redirect_to @payroll, notice: "Payroll updated successfully."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @payroll.destroy!
    redirect_to payrolls_path, notice: "Payroll deleted.", status: :see_other
  end

  private

  def set_payroll
    @payroll = Payroll.includes(payroll_deductions: :deduction).find_by(id: params[:id])
    redirect_to payrolls_path, alert: "Payroll not found." if @payroll.nil?
  end

  # Keeps the payroll filters across visits that carry no filter of their own —
  # the navbar link, and the redirects after generate/delete. A real refresh (F5)
  # never needed this: the filters are in the URL.
  #
  # Any filter key in the URL means the user just expressed an intent, so it wins
  # and replaces what was saved. That is what makes the chips and "Clear all" work:
  # they always carry the dates, so a removed company or payment method is stored
  # as removed rather than being restored from the previous visit.
  def restore_saved_filters
    if REMEMBERED_FILTERS.any? { |key| params.key?(key) }
      session[:payroll_filters] = current_filter_params
    elsif session[:payroll_filters].present?
      params.merge!(session[:payroll_filters])
    end
  end

  def current_filter_params
    params.permit(:start_date, :end_date, :payment_method, companies: [])
          .to_h
          .reject { |_k, v| v.blank? }
  end

  def set_date_filters
    @start_date = params[:start_date].presence || Date.today.beginning_of_month.to_s
    @end_date   = params[:end_date].presence   || Date.today.end_of_month.to_s
  end

  def fetch_filtered_payrolls
    query = Payroll.includes(:employee, payroll_deductions: :deduction)
                   .where(start_date: @start_date..@end_date)

    # Bulk-select: when specific rows are chosen, restrict to them (still within
    # the period + other filters, which the selected rows already satisfy).
    if params[:payroll_ids].present?
      query = query.where(id: Array(params[:payroll_ids]))
    end

    if params[:companies].present?
      query = query.joins(:employee).where(employees: { company: params[:companies] })
    end

    if params[:payment_method].present?
      query = query.joins(:employee).where(employees: { payment_method: params[:payment_method] })
    end

    query.order("employees.name ASC")
  end

  def send_summary_excel
    display_name = Array(params[:companies]).size == 1 ? params[:companies].first : "Multiple Companies"
    period_label = "#{@start_date} to #{@end_date}"
    combined     = params[:combined].present?

    generator = ExcelSummaryGenerator.new(@payrolls, period_label, display_name, combined: combined)
    workbook = generator.generate

    prefix = combined ? "Payroll_Summary_Combined" : "Payroll_Summary"
    send_data workbook.stream.read,
              filename: "#{prefix}_#{@start_date}.xlsx",
              type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
  end

  def payroll_params
    params.require(:payroll).permit(
      :employee_id, :start_date, :end_date, :daily_rate, :days_worked,
      :allowance, :basic_pay, :overtime_pay, :rest_day_pay, :holiday_pay,
      :night_diff_pay, :gross_pay, :total_deductions, :net_pay, :status,
      deduction_ids: [],
      payroll_deductions_attributes: [ :id, :note, :amount, :_destroy ]
    )
  end

  # Deduction amount fields from the form. Phase 5: these are no longer columns;
  # they are persisted as line items via Payroll#apply_amount_fields.
  def amount_field_params
    return {} unless params[:payroll]

    params[:payroll].permit(
      :sss_amount, :phic_amount, :hdmf_amount, :sss_loan, :hdmf_loan,
      :cash_advance, :rice_deduction, :materials_deduction, :groceries_deduction, :overpayment,
      :late_ut_amount
    ).to_h
  end

  # Reimbursement rows (additions to pay) from the edit form. Rebuilt each save
  # via Payroll#apply_reimbursements, so removed rows are simply dropped.
  def reimbursement_params
    return [] unless params[:payroll]

    Array(params[:payroll][:reimbursements]).map do |row|
      permitted = row.respond_to?(:permit) ? row.permit(:description, :amount) : row
      { description: permitted[:description], amount: permitted[:amount] }
    end
  end
end
