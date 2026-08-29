class PayrollGenerator
  # Night shift differential: a flat share of the base hourly rate for each hour
  # worked between 22:00 and 06:00, added on top of whatever the hour earns.
  NIGHT_DIFF_RATE = 0.10

  # Time records skipped because they carry no usable punches. Surfaced after
  # generation so HR is told the day was left out, rather than discovering a short
  # payslip later.
  attr_reader :skipped_incomplete_count

  def initialize(start_date:, end_date:, employees:)
    @start_date = start_date
    @end_date   = end_date
    @employees  = Array(employees)
    @skipped_incomplete_count = 0
  end

  def generate!
    Payroll.transaction do
      @employees.each do |employee|
        # destroy_all triggers Payroll#reset_pending_deductions before each destroy,
        # which resets applied pending_deductions back to pending so they re-apply.
        Payroll.where(
          employee: employee,
          start_date: @start_date,
          end_date: @end_date,
          status: "draft"
        ).destroy_all

        process_employee(employee)
      end
    end
  end

  private

  def process_employee(employee)
    # 1. Calculation Setup
    daily_rate = employee.basic_rate.to_f
    all_period_dtrs = employee.daily_time_records.where(date: @start_date..@end_date)

    # A record missing either punch is not processed: it has no slices to pay, it is
    # not a day worked, it draws no allowance, and it is not attendance evidence for
    # the day-before holiday rule. Counting the ROW rather than the work used to
    # award a full day's allowance and inflate days_worked off an empty row. Reading
    # the minute columns from complete records only also protects against rows
    # written before the reset fix, which can still hold stale counters.
    @skipped_incomplete_count += all_period_dtrs.incomplete.count
    # Loaded once: the per-day pay basis below needs the records themselves, not
    # just their ids, and a period is a handful of rows.
    period_dtrs = all_period_dtrs.complete.to_a

    dtr_ids   = period_dtrs.map(&:id)
    dtr_dates = period_dtrs.map(&:date).to_set

    # The hourly rate is per DAY, not per employee. basic_rate buys one full
    # scheduled day, so a day rostered for 11 paid hours prices its hours at
    # basic_rate/11 while an 8-hour day in the same period prices them at
    # basic_rate/8. Each record supplies its own basis from its shift snapshot, so
    # a schedule change never re-prices days already worked (and a period that
    # straddles such a change pays each day on the schedule it was worked under).
    hourly_rate_by_dtr = period_dtrs.to_h { |dtr| [ dtr.id, dtr.hourly_rate(daily_rate) ] }
    default_hourly_rate = daily_rate / (DailyTimeRecord::DEFAULT_PAID_MINUTES / 60.0)

    # Extend lookback 14 days before the period so the "day before" check for absent
    # holiday pay can qualify a preceding work day that falls outside the period.
    lookback_dates = employee.daily_time_records.complete
                             .where(date: (@start_date - 14.days)...@start_date)
                             .pluck(:date).to_set
    qualifying_dates = dtr_dates | lookback_dates
    days_present = dtr_ids.count
    total_allowance = (employee.allowance_per_day.to_f * days_present)

    # 2. Process Time Slices
    #
    # Days carrying a manual override are priced from the override instead (step
    # 2a). Their slices are skipped entirely rather than blended, so an overridden
    # day is exactly what the operator entered and nothing leaks through from the
    # computation it replaced.
    overridden = period_dtrs.select(&:overridden?)
    overridden_ids = overridden.map(&:id).to_set

    slices = TimeSlice.where(daily_time_record_id: dtr_ids)
    totals = { basic_pay: 0.0, overtime_pay: 0.0, holiday_pay: 0.0, rest_day_pay: 0.0, night_diff_pay: 0.0 }

    slices.each do |slice|
      next if overridden_ids.include?(slice.daily_time_record_id)

      duration_mins = slice.minutes.to_f
      next if duration_mins <= 0

      multiplier = (slice.multiplier_percent.to_f > 0 ? slice.multiplier_percent.to_f : 100.0) / 100.0
      # Priced at ITS OWN day's rate — the slice's day decides the divisor.
      hourly_rate = hourly_rate_by_dtr.fetch(slice.daily_time_record_id, default_hourly_rate)
      slice_money = (duration_mins / 60.0) * hourly_rate * multiplier

      # Determine category
      is_holiday = slice.holiday || slice.multiplier_code&.start_with?("RH", "SNWH")
      is_rest    = slice.rest_day || slice.multiplier_code&.split("-")&.include?("RD")

      if is_holiday
        totals[:holiday_pay] += slice_money
      elsif is_rest
        totals[:rest_day_pay] += slice_money
      elsif slice.overtime
        totals[:overtime_pay] += slice_money
      else
        totals[:basic_pay] += slice_money
      end

      if slice.night_diff
        # Additive, not compounded: a flat 10% of the BASE hourly rate for each
        # night hour, whatever else that hour earns. Multiplying by the slice's
        # premium made the night differential grow with the day's rate — a night
        # hour on a rest-day OT was paid 169% x 10% — so the same hour of darkness
        # was worth more on a premium day. Equivalent to paying the hour at
        # (multiplier + NIGHT_DIFF_RATE) x rate. Plain night hours are unaffected.
        totals[:night_diff_pay] += (duration_mins / 60.0) * hourly_rate * NIGHT_DIFF_RATE
      end

      slice.update_column(:pay, slice_money.round(2))
    end

    # 2a. Manually overridden days, priced by DailyTimeRecord#override_pay — the
    # same method PayrollBreakdown uses to explain them, so the payslip can never
    # disagree with the payroll. Minute overrides still go through the rate table,
    # so the money remains `minutes x rate x multiplier`.
    overridden.each do |dtr|
      pay = dtr.override_pay(daily_rate, holiday: holiday_for(dtr.date), multipliers: multiplier_cache)

      totals[pay[:bucket]]              += pay[:base]
      totals[ot_bucket(pay[:bucket])]   += pay[:overtime]
      totals[:night_diff_pay]           += pay[:night_diff]
    end

    # 2b. Restore tardiness to a "whole" basic pay. A late clock-in or an early
    # clock-out logs fewer paid minutes, so basic_pay is already reduced by both.
    # Add that value back here (so gross reflects the full scheduled day) and deduct
    # it explicitly as a "Late / UT" line item below. Net-neutral, but the payslip
    # shows the whole salary minus an itemized deduction, and statutory bases sit on
    # full pay. The slicer counts these only on ordinary scheduled work days, so this
    # always restores at the plain hourly rate.
    # Minutes forgiven by the late grace are restored but NOT deducted — that is what
    # makes the grace actually forgive. Everything else nets out as before.
    # Valued day by day rather than as one summed minute count: each day's minute
    # is worth that day's rate, and a period can mix schedules. Summing minutes
    # first and pricing them once would value a short day's lateness at a long
    # day's rate (or the reverse), and the add-back would no longer cancel the
    # deduction exactly.
    restored_value = 0.0
    late_ut_value  = 0.0

    period_dtrs.each do |dtr|
      # An overridden day is already exactly what the operator said it pays;
      # restoring tardiness on top would add pay they did not ask for.
      next if dtr.overridden?

      rate     = hourly_rate_by_dtr.fetch(dtr.id, default_hourly_rate) / 60.0
      lost     = dtr.late_minutes.to_i + dtr.undertime_minutes.to_i
      forgiven = dtr.late_forgiven_minutes.to_i

      restored_value += lost * rate
      late_ut_value  += (lost - forgiven) * rate
    end

    totals[:basic_pay] += restored_value.round(2)
    late_ut_value = late_ut_value.round(2)

    # 3. Regular holiday pay for absent-but-eligible employees
    absent_pay = absent_holiday_pay(employee, dtr_dates, qualifying_dates)
    totals[:holiday_pay] += absent_pay

    # 4. Final Gross Calculation
    #
    # Round every component to centavos BEFORE totalling, and build gross from the
    # rounded parts. Only gross_pay and net_pay carry `scale: 2` in the schema —
    # basic_pay, overtime_pay and the rest have no scale, so they stored whatever
    # the float arithmetic produced (`basic_pay: 6110.005`,
    # `overtime_pay: 39.16666666666666`). Gross was then rounded from those raw
    # values while the payslip printed each line rounded, so the lines did not add
    # up to the total an employee was paid: 6110.01 + 39.17 + 260.00 = 6409.18
    # against a gross of 6409.17. A payslip has to reconcile against itself.
    totals.transform_values! { |v| v.round(2) }
    total_allowance = total_allowance.round(2)

    gross_pay = (totals.values.sum + total_allowance).round(2)

    # 4. Create Payroll Record
    payroll = Payroll.create!(
      employee: employee,
      start_date: @start_date,
      end_date: @end_date,
      daily_rate: employee.basic_rate,
      days_worked: days_present,
      basic_pay: totals[:basic_pay],
      allowance: total_allowance,
      overtime_pay: totals[:overtime_pay],
      holiday_pay: totals[:holiday_pay],
      rest_day_pay: totals[:rest_day_pay],
      night_diff_pay: totals[:night_diff_pay],
      gross_pay: gross_pay,
      absent_holiday_pay: absent_pay.round(2),
      net_pay: gross_pay, # Will be updated after deductions
      status: "draft",
      processed_at: Time.current
    )

    # 5. Apply deductions — standard (with any custom overrides) and statutory together
    # so destroy_all inside apply_all_deductions does not wipe standard deductions.
    payroll.apply_all_deductions(
      sss: employee.apply_sss,
      ph:  employee.apply_phic,
      pi:  employee.apply_hdmf,
      late_ut: late_ut_value
    )
    payroll
  end

  # --- MANUAL OVERRIDES ---

  # Overtime on a premium day stays in that day's bucket, exactly as it does for a
  # computed day — rest-day overtime money belongs under rest-day pay.
  def ot_bucket(bucket) = bucket == :basic_pay ? :overtime_pay : bucket

  def holiday_for(date)
    @holiday_cache ||= Holiday.where(date: @start_date..@end_date).index_by(&:date)
    @holiday_cache[date]
  end

  def multiplier_cache
    @multiplier_cache ||= PayMultiplier.all.index_by(&:code)
  end

  # Returns the total holiday pay owed to an employee who was absent on regular holidays
  # but present on the last scheduled work day before each holiday (day-before rule).
  # period_dates  — DTRs within the payroll period (used to detect worked holidays)
  # qualifying_dates — period_dates plus up to 14 days lookback (used to check day-before attendance)
  def absent_holiday_pay(employee, period_dates, qualifying_dates)
    holidays = Holiday.where(date: @start_date..@end_date, holiday_type: "regular")
    total = 0.0

    holidays.each do |holiday|
      # Skip if holiday falls on the employee's rest day
      next unless employee.work_days.include?(holiday.date.strftime("%A"))

      # Skip if employee already has a DTR on the holiday (paid via time slices)
      next if period_dates.include?(holiday.date)

      # Find the last scheduled work day before the holiday
      prev_work_day = last_work_day_before(holiday.date, employee.work_days)
      next unless prev_work_day

      # Employee must have worked that day to qualify — check the extended date set
      next unless qualifying_dates.include?(prev_work_day)

      total += employee.basic_rate.to_f
    end

    total
  end

  # Walks backward from a date to find the most recent day the employee is scheduled to work.
  def last_work_day_before(date, work_days)
    check = date - 1.day
    14.times do
      return check if work_days.include?(check.strftime("%A"))
      check -= 1.day
    end
    nil
  end
end
