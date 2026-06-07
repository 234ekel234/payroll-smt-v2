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
      late_count:   records.count { |r| r.late_minutes.to_i.positive? },
      late_minutes: records.sum { |r| r.late_minutes.to_i },
      ot_hours:     (records.sum { |r| r.overtime_minutes.to_i } / 60.0).round(1),
      work_hours:   (records.sum { |r| worked_minutes(r) } / 60.0).round(1)
    }
  end

  def thirteenth_month
    @year = (params[:year].presence || Date.today.year).to_i
    @companies = Employee.distinct.pluck(:company).compact.sort

    employees = Employee.all
    employees = employees.where(company: params[:company]) if params[:company].present?

    @rows = employees.order(:name).map do |employee|
      result = ThirteenthMonthCalculator.for(employee, @year)
      { employee: employee, ytd_basic: result[:ytd_basic], thirteenth_month: result[:thirteenth_month] }
    end
    # Only show employees with earnings in the year.
    @rows.reject! { |r| r[:ytd_basic].zero? } if params[:hide_zero] == "1"
  end

  private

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
