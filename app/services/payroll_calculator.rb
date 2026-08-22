# app/services/payroll_calculator.rb
class PayrollCalculator
  def self.calculate_all(employee, reference_date, apply_sss: false, apply_ph: false, apply_pi: false)
    # Current Gross is for display (we can still calculate this from minutes for the UI)
    current_gross = calculate_period_gross_from_minutes(employee, reference_date)

    # Contractual Base (Daily Rate * 26)
    projected_monthly = (employee.basic_rate || 0) * 26

    # SSS Logic: Look for the actual Payroll record from last month
    sss_ee = 0.0
    if apply_sss
      # Search for a payroll record in the previous month
      last_month_date = reference_date.last_month
      actual_last_month_pay = lookup_past_payroll_gross(employee, last_month_date)

      # If found, use actual. If not (new hire/no history), use Projected Monthly fallback.
      sss_base = actual_last_month_pay > 0 ? actual_last_month_pay : projected_monthly
      sss_ee = calculate_sss_contribution(sss_base)
    end

    ph_ee = apply_ph ? calculate_philhealth_contribution(projected_monthly) : 0
    pi_ee = apply_pi ? calculate_pagibig_contribution(projected_monthly) : 0

    {
      current_gross: current_gross.round(2),
      sss_ee: sss_ee.round(2),
      philhealth_ee: ph_ee.round(2),
      pagibig_ee: pi_ee.round(2),
      total_deductions: (sss_ee + ph_ee + pi_ee).round(2)
    }
  end

  private

  # The SSS contribution base: last month's actual gross, SUMMED across every
  # payroll that started in the month.
  #
  # This used to take only the most recent payroll of the month. That is correct
  # only when a month is exactly one payroll — but periods here are arbitrary and
  # often short (3-5 days), so a single run is a fraction of the monthly salary
  # and lands the employee in a far lower SSS bracket than they belong in.
  #
  # Payrolls are attributed to a month by their start_date, so a period spanning a
  # month boundary counts wholly toward the month it began in. Overlapping periods
  # within a month (the same days payrolled twice) would double-count, but that is
  # a data-entry anomaly, not a supported cycle.
  def self.lookup_past_payroll_gross(employee, date)
    employee.payrolls
            .where(start_date: date.beginning_of_month..date.end_of_month)
            .sum(:gross_pay)
            .to_f
  end

  # Keep this to show the "Gross Pay" on the current January draft.
  # Each day is valued at its own hourly rate (daily rate over that day's
  # scheduled paid hours), matching how PayrollGenerator actually prices slices —
  # a fixed /8 overstated every day rostered longer than eight paid hours.
  def self.calculate_period_gross_from_minutes(employee, date)
    daily_rate = employee.basic_rate.to_f

    records = employee.daily_time_records
                      .where(date: date.beginning_of_month..date.end_of_month)
                      .to_a
    minutes_by_dtr = TimeSlice.where(daily_time_record_id: records.map(&:id))
                              .group(:daily_time_record_id)
                              .sum(:minutes)

    records.sum do |dtr|
      (minutes_by_dtr[dtr.id].to_f / 60.0) * dtr.hourly_rate(daily_rate)
    end
  end

  # (Keep your existing calculate_sss_contribution, ph, and pi methods below...)
  def self.calculate_sss_contribution(salary)
    bracket = GovDeductionBracket.sss.where("range_min <= ? AND range_max >= ?", salary, salary).first
    return bracket.amount.to_f if bracket

    # Salary exceeds the highest bracket — cap at the maximum contribution
    max_bracket = GovDeductionBracket.sss.order(range_max: :desc).first
    max_bracket ? max_bracket.amount.to_f : 0.0
  end

  def self.calculate_philhealth_contribution(salary)
    bracket = GovDeductionBracket.philhealth.where("range_min <= ? AND range_max >= ?", salary, salary).first
    return (salary * 0.025).round(2) if bracket.nil? || bracket.amount.to_f == 0.0
    bracket.amount.to_f
  end

  def self.calculate_pagibig_contribution(salary)
    bracket = GovDeductionBracket.pagibig.where("range_min <= ? AND range_max >= ?", salary, salary).first
    return 200.0 if bracket.nil?
    # amount: 0 signals percentage-based: 1% for salaries <= 1,500
    bracket.amount.to_f == 0.0 ? (salary * 0.01).round(2) : bracket.amount.to_f
  end
end
