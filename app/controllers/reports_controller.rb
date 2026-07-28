class ReportsController < ApplicationController
  # Monthly attendance calendar for a single employee.
  def attendance
    @month       = parse_month(params[:month]) || Date.today.beginning_of_month
    @month_start = @month.beginning_of_month
    @month_end   = @month.end_of_month
    @prev_month  = (@month << 1).strftime("%Y-%m")
    @next_month  = (@month >> 1).strftime("%Y-%m")

    @companies = Employee.where.not(company: [ nil, "" ]).distinct.pluck(:company).sort
    @company   = params[:company].presence

    scope = Employee.order(:name)
    scope = scope.where(company: @company) if @company
    @employees = scope
    @employee  = @employees.find_by(id: params[:employee_id]) || @employees.first
    return unless @employee

    dtrs     = @employee.daily_time_records.where(date: @month_start..@month_end).index_by(&:date)
    holidays = Holiday.where(date: @month_start..@month_end).index_by(&:date)

    @days = (@month_start..@month_end).map do |date|
      dtr      = dtrs[date]
      holiday  = holidays[date]
      work_day = @employee.work_days.include?(date.strftime("%A"))
      status =
        if dtr                  then :present
        elsif holiday           then :holiday
        elsif !work_day         then :rest
        elsif date > Date.today then :future
        else                         :absent
        end
      { date: date, dtr: dtr, holiday: holiday, work_day: work_day, status: status }
    end

    records = dtrs.values
    @stats = {
      present:      @days.count { |d| d[:status] == :present },
      absent:       @days.count { |d| d[:status] == :absent },
      late_count:   records.count { |r| r.late_minutes.to_i.positive? || r.undertime_minutes.to_i.positive? },
      late_minutes: records.sum { |r| r.late_minutes.to_i + r.undertime_minutes.to_i },
      ot_hours:     (records.sum { |r| r.overtime_minutes.to_i } / 60.0).round(1),
      work_hours:   (records.sum { |r| worked_minutes(r) } / 60.0).round(1)
    }
  end

  def thirteenth_month
    @year = (params[:year].presence || Date.today.year).to_i
    @quarter = params[:quarter].presence&.to_i
    @quarter = nil unless [ 1, 2, 3, 4 ].include?(@quarter)
    @period_label = @quarter ? "Q#{@quarter} #{@year}" : @year.to_s
    @companies = Employee.distinct.pluck(:company).compact.sort

    employees = Employee.all
    employees = employees.where(company: params[:company]) if params[:company].present?

    @rows = employees.order(:name).map do |employee|
      result = @quarter ? ThirteenthMonthCalculator.for_quarter(employee, @year, @quarter)
                        : ThirteenthMonthCalculator.for(employee, @year)
      { employee: employee, basic: result[:basic], thirteenth_month: result[:thirteenth_month] }
    end
    # Only show employees with earnings in the period.
    @rows.reject! { |r| r[:basic].zero? } if params[:hide_zero] == "1"

    # Group into per-company sections (with subtotals rendered in the view).
    @grouped = @rows.group_by { |r| r[:employee].company.presence || "Unassigned" }
                    .sort_by { |company, _| company.to_s.downcase }
  end

  # Statutory remittance report — SSS / PhilHealth / Pag-IBIG employee
  # contributions for a month, grouped by company, with government ID numbers.
  AGENCIES = { "SSS" => :sss, "PHIC" => :phic, "HDMF" => :hdmf }.freeze

  def remittance
    @month       = parse_month(params[:month]) || Date.today.beginning_of_month
    @month_start = @month.beginning_of_month
    @month_end   = @month.end_of_month
    @companies   = Employee.where.not(company: [ nil, "" ]).distinct.pluck(:company).sort
    @company     = params[:company].presence
    @agency      = params[:agency].presence_in(%w[SSS PHIC HDMF])

    items = PayrollDeduction.statutory
                            .includes(payroll: :employee)
                            .where(payrolls: { start_date: @month_start..@month_end })
    items = items.where(payrolls: { employee_id: Employee.where(company: @company).select(:id) }) if @company

    # employee => { sss:, phic:, hdmf: }
    totals = Hash.new { |h, k| h[k] = { sss: 0.0, phic: 0.0, hdmf: 0.0 } }
    items.each do |pd|
      emp = pd.payroll&.employee
      next unless emp

      kind = AGENCIES[pd.label.to_s.upcase]
      totals[emp][kind] += pd.amount.to_f if kind
    end

    @rows = totals.map do |emp, amounts|
      { employee: emp, sss: amounts[:sss], phic: amounts[:phic], hdmf: amounts[:hdmf],
        total: amounts.values.sum.round(2) }
    end
    # When a single agency is selected, keep only employees who have it.
    if @agency
      key = AGENCIES[@agency]
      @rows.select! { |r| r[key].positive? }
    end
    @rows.sort_by! { |r| [ r[:employee].company.to_s, r[:employee].name.to_s ] }
    @grouped = @rows.group_by { |r| r[:employee].company.presence || "Unassigned" }

    respond_to do |format|
      format.html
      format.xlsx do
        send_data build_remittance_xlsx.to_stream.read,
                  filename: "Remittance_#{@month.strftime('%Y_%m')}.xlsx",
                  type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
      end
    end
  end

  private

  def build_remittance_xlsx
    package = Axlsx::Package.new
    wb = package.workbook
    bold = wb.styles.add_style(b: true)
    money = wb.styles.add_style(num_fmt: 4) # #,##0.00

    wb.add_worksheet(name: "Remittance #{@month.strftime('%b %Y')}") do |sheet|
      sheet.add_row [ "Statutory Remittance — #{@month.strftime('%B %Y')}" ], style: bold
      sheet.add_row [ "Company", "Employee", "SSS No.", "SSS", "PhilHealth No.", "PhilHealth",
                      "Pag-IBIG No.", "Pag-IBIG", "Total" ], style: bold

      @grouped.each do |company, rows|
        rows.each do |r|
          e = r[:employee]
          sheet.add_row [
            company, e.name, e.sss_number, r[:sss], e.philhealth_number, r[:phic],
            e.pagibig_number, r[:hdmf], r[:total]
          ], style: [ nil, nil, nil, money, nil, money, nil, money, money ]
        end
      end

      sheet.add_row [ "TOTAL", nil, nil, @rows.sum { |r| r[:sss] }, nil, @rows.sum { |r| r[:phic] },
                      nil, @rows.sum { |r| r[:hdmf] }, @rows.sum { |r| r[:total] } ],
                    style: [ bold, nil, nil, money, nil, money, nil, money, money ]
    end
    package
  end

  # Accepts an HTML month input ("YYYY-MM"); returns the first of that month.
  def parse_month(value)
    return nil if value.blank?

    Date.strptime(value, "%Y-%m").beginning_of_month
  rescue ArgumentError
    nil
  end

  def worked_minutes(dtr)
    return 0 unless dtr.clock_in && dtr.clock_out

    ((dtr.clock_out - dtr.clock_in) / 60).to_i
  end
end
