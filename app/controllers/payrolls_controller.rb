class PayrollsController < ApplicationController
  # Filters the index remembers between visits. `payroll_ids` (bulk-select) is
  # deliberately excluded — that's a transient selection, not a filter.
  REMEMBERED_FILTERS = %w[start_date end_date companies payment_method].freeze

  before_action :require_staff, only: %i[new create edit update destroy generate regenerate]
  before_action :set_payroll, only: %i[show edit update destroy regenerate]
  before_action :restore_saved_filters, only: :index
  before_action :set_date_filters, only: %i[index bulk_print download_summary]

  PER_PAGE = 25

  def index
    scope = fetch_filtered_payrolls
    @companies = Employee.distinct.pluck(:company).compact.sort

    respond_to do |format|
      format.html do
        # The stat tiles describe the whole filtered period, so they are aggregated
        # in SQL over the full scope. Summing the paginated rows instead would
        # quietly turn "Gross for this period" into "gross on this page".
        @totals = period_totals(scope)
        @pagy, @payrolls = pagy(scope, limit: PER_PAGE)
      end
      # The summary workbook is the whole period by definition — never a page.
      format.xlsx do
        @payrolls = scope
        send_summary_excel
      end
    end
  end

  def show
    @payroll = Payroll.includes(payroll_deductions: :deduction).find(params[:id])

    # Per-day view of how the totals were reached, derived the same way the
    # generator derived them so the rows add up to the payroll's own earnings.
    @breakdown = PayrollBreakdown.new(@payroll)

    records          = @payroll.daily_time_records.to_a
    dtr_ids          = records.map(&:id)

    # A "day" is that record's OWN scheduled paid hours — the same basis payroll
    # priced it at — not a flat eight. Held per record so a period spanning two
    # schedules converts each day against the one it was actually worked under.
    @day_basis = records.to_h { |d| [ d.id, d.paid_minutes_basis ] }

    slices           = TimeSlice.where(daily_time_record_id: dtr_ids)
    holiday_slices   = slices.where(holiday: true)
    rd_slices        = slices.where(rest_day: true, holiday: false)
    reg_slices       = slices.where(overtime: false, holiday: false, rest_day: false, night_diff: false)
    nd_slices        = slices.where(night_diff: true)

    # ALL overtime, so the tile agrees with DailyTimeRecord#overtime_minutes.
    # Scoped to ordinary days it reported "0h 00m" to an employee who had just
    # worked two hours of overtime on a rest day: those minutes are real overtime,
    # they were simply priced inside the rest-day bucket. Overtime is an overlay on
    # the day type here, not a bucket beside it — the same way Night Diff already
    # counts minutes that also appear under Holiday/RD.
    ot_slices        = slices.where(overtime: true)

    @slice_holiday_mins  = holiday_slices.sum(:minutes)
    @slice_rd_mins       = rd_slices.sum(:minutes)
    @slice_ot_mins       = ot_slices.sum(:minutes)
    @slice_reg_mins      = reg_slices.sum(:minutes)
    @slice_nd_mins       = nd_slices.sum(:minutes)

    # The share of that overtime worked on a rest day or holiday. Its premium is
    # paid inside the Holiday/RD figure, not under Overtime Pay, so the payslip
    # says so rather than appearing to contradict an "Overtime Pay ₱0.00" line.
    @slice_ot_premium_mins = @slice_ot_mins -
                             slices.where(overtime: true, holiday: false, rest_day: false).sum(:minutes)

    @slice_holiday_days  = equivalent_days(holiday_slices)
    @slice_rd_days       = equivalent_days(rd_slices)
    @slice_ot_days       = equivalent_days(ot_slices)
    @slice_reg_days      = equivalent_days(reg_slices)
    @slice_nd_days       = equivalent_days(nd_slices)

    @total_clocked_mins  = @payroll.daily_time_records.sum { |d|
      d.clock_out && d.clock_in ? ((d.clock_out - d.clock_in) / 60).to_i : 0
    }
    @late_mins           = DailyTimeRecord.where(id: dtr_ids).sum(:late_minutes)
    @ut_mins             = DailyTimeRecord.where(id: dtr_ids).sum(:undertime_minutes)
    @forgiven_mins       = DailyTimeRecord.where(id: dtr_ids).sum(:late_forgiven_minutes)
    # Tardiness comes off the minute columns, not the slices, so it converts
    # straight from each record rather than through equivalent_days.
    @tardy_days          = records.sum { |d|
      basis = d.paid_minutes_basis
      basis.positive? ? (d.late_minutes.to_i + d.undertime_minutes.to_i) / basis.to_f : 0.0
    }.round(2)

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

    # generate! is all-or-nothing: it wraps every employee in one transaction and
    # raises on failure, so there is no falsey return to branch on. Rescue the
    # rollback instead of testing a value that was always truthy.
    begin
      generator.generate!
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.error("Payroll generation failed: #{e.class}: #{e.message}")
      redirect_to payrolls_path, alert: "Error during batch generation: #{e.message}" and return
    end

    notice = "Generated payroll for #{employees_to_process.count} employees."
    if generator.skipped_incomplete_count > 0
      # Say so at the moment it matters: these days were left out of the payslips
      # entirely, and the fix is to complete the punches and re-generate.
      notice += " #{helpers.pluralize(generator.skipped_incomplete_count, 'time record')} " \
                "had a missing clock-in or clock-out and #{generator.skipped_incomplete_count == 1 ? 'was' : 'were'} skipped."
    end

    redirect_to payrolls_path(start_date: start_date, end_date: end_date), notice: notice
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
      # Editing the Cash Advance figure has to move the advance's balance and its
      # payment ledger too, or the payslip and the balance drift apart for good.
      @payroll.sync_cash_advance_ledger!
      @payroll.apply_reimbursements(reimbursement_params)
      @payroll.calculate_final_amounts!
      redirect_to @payroll, notice: "Payroll updated successfully."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # Re-runs generation for this one employee and period. The batch form does the
  # same thing for a whole company, which is a blunt instrument when you have just
  # corrected one day — and applying a manual override requires a re-generation,
  # so there needs to be a direct path to it.
  #
  # Generation REPLACES the record rather than updating it, so the id changes and
  # this redirects to the new payroll.
  def regenerate
    # Only drafts are replaced (PayrollGenerator scopes its delete to them), so
    # regenerating anything else would leave the original in place and add a
    # second payroll for the same period beside it.
    unless @payroll.status.to_s == "draft"
      redirect_to @payroll, alert: "Only draft payrolls can be re-generated. " \
                                   "This one is #{@payroll.status}." and return
    end

    employee   = @payroll.employee
    start_date = @payroll.start_date
    end_date   = @payroll.end_date

    generator = PayrollGenerator.new(start_date: start_date, end_date: end_date, employees: [ employee ])
    begin
      generator.generate!
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.error("Payroll re-generation failed: #{e.class}: #{e.message}")
      redirect_to @payroll, alert: "Could not re-generate: #{e.message}" and return
    end

    fresh = Payroll.find_by(employee: employee, start_date: start_date, end_date: end_date)

    notice = "Re-generated payroll for #{employee.name}."
    if generator.skipped_incomplete_count.positive?
      notice += " #{helpers.pluralize(generator.skipped_incomplete_count, 'time record')} " \
                "had a missing punch and #{generator.skipped_incomplete_count == 1 ? 'was' : 'were'} skipped."
    end

    redirect_to(fresh || payrolls_path, notice: notice)
  end

  def destroy
    @payroll.destroy!
    redirect_to payrolls_path, notice: "Payroll deleted.", status: :see_other
  end

  private

  # Converts a set of time slices into equivalent DAYS, each against its own
  # record's scheduled paid minutes. Grouped by record rather than summed first,
  # because the divisor is per day: 660 regular minutes is one full day for an
  # 11-hour roster and 1.38 days for an 8-hour one.
  def equivalent_days(scope)
    scope.group(:daily_time_record_id).sum(:minutes).sum { |dtr_id, minutes|
      basis = @day_basis[dtr_id].to_i
      basis.positive? ? minutes / basis.to_f : 0.0
    }.round(2)
  end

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

  # Aggregates for the stat tiles, over the whole filtered period. `except` drops
  # the row-rendering eager-load and the ORDER BY, which a SUM has no use for; the
  # employees join is kept because the filters may reference it.
  def period_totals(scope)
    base = scope.except(:includes, :eager_load, :preload, :order)

    {
      count:      base.count,
      gross:      base.sum(:gross_pay).to_f,
      deductions: base.sum(:total_deductions).to_f,
      net:        base.sum(:net_pay).to_f
    }
  end

  def fetch_filtered_payrolls
    # Join employees up front rather than only inside the conditional filters: the
    # ORDER BY below names the table, and relying on Rails to infer that from
    # `includes` alone is fragile. employee is a required belongs_to, so an inner
    # join drops nothing.
    query = Payroll.joins(:employee)
                   .includes(:employee, payroll_deductions: :deduction)
                   .where(start_date: @start_date..@end_date)

    # Bulk-select: when specific rows are chosen, restrict to them (still within
    # the period + other filters, which the selected rows already satisfy).
    if params[:payroll_ids].present?
      query = query.where(id: Array(params[:payroll_ids]))
    end

    if params[:companies].present?
      query = query.where(employees: { company: params[:companies] })
    end

    if params[:payment_method].present?
      query = query.where(employees: { payment_method: params[:payment_method] })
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
