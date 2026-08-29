# Per-day view of how a payroll was computed.
#
# The payslip totals answer "what was paid"; this answers "which day paid it".
# Every figure here is derived the same way PayrollGenerator derives it — the same
# per-day hourly rate, the same night-differential rule, the same late/undertime
# restore — so the rows add up to the payroll's own earnings rather than offering a
# second opinion. `reconciles?` asserts exactly that, and the payslip shows a
# warning when it fails rather than quietly printing two different truths.
#
# Days are read from the payroll's period. Incomplete records are included as rows
# (an operator needs to see the gap) but contribute nothing, mirroring the
# generator, which skips them entirely.
class PayrollBreakdown
  Row = Struct.new(
    :record, :hourly_rate, :slice_pay, :night_diff_pay, :restored_pay,
    :computed_total, :total,
    keyword_init: true
  ) do
    def date          = record.date
    def incomplete?   = record.incomplete?
    def worked_minutes = record.time_slices.sum { |s| s.minutes.to_i }
    def late_minutes   = record.late_minutes.to_i
    def undertime_minutes = record.undertime_minutes.to_i
    def overtime_minutes  = record.overtime_minutes.to_i
    def night_diff_minutes = record.night_diff_minutes.to_i

    # The day's pay classification, taken from its own slices rather than guessed
    # from the calendar — a slice already carries the resolved multiplier.
    def multiplier_codes
      record.time_slices.map(&:multiplier_code).compact.uniq
    end

    def day_type
      return "Incomplete" if incomplete?
      codes = multiplier_codes
      return "Absent" if codes.empty?
      codes.join(" + ")
    end

    def overridden?               = record.overridden?
    def override_amount?          = record.override_amount?
    def override_reason           = record.override_reason
    def override_recently_cleared? = record.override_recently_cleared?

    # True when the operator's figure differs from what the computation produced —
    # the case worth drawing attention to on the payslip.
    def override_changes_pay? = overridden? && (total - computed_total).abs >= 0.01
  end

  def initialize(payroll)
    @payroll = payroll
  end

  def rows
    @rows ||= begin
      records = @payroll.daily_time_records.includes(:time_slices).sort_by(&:date)
      daily_rate = @payroll.daily_rate.to_f

      # Priced with the same caches the generator uses. Without them, each
      # overridden day costs one Holiday lookup and two PayMultiplier lookups.
      holidays = Holiday.where(date: @payroll.start_date..@payroll.end_date).index_by(&:date)
      multipliers = PayMultiplier.all.index_by(&:code) if records.any?(&:overridden?)

      records.map do |record|
        hourly = record.hourly_rate(daily_rate)
        slices = record.time_slices

        # Priced from the slice itself rather than read from its `pay` column. The
        # generator only writes that column for days it actually priced, so an
        # overridden day's slices carry nothing — and "what this day would have
        # paid" is exactly the figure the payslip needs to show beside an override.
        # Same formula the generator uses, so the two agree for ordinary days.
        slice_pay = slices.sum do |s|
          percent = s.multiplier_percent.to_f
          percent = 100.0 unless percent.positive?
          (s.minutes.to_i / 60.0) * hourly * (percent / 100.0)
        end
        night_pay = slices.select(&:night_diff)
                          .sum { |s| (s.minutes.to_i / 60.0) * hourly * PayrollGenerator::NIGHT_DIFF_RATE }
        # Late and undertime are restored into pay and deducted again as the
        # "Late / UT" line, so the day's gross contribution includes them.
        restored = (record.late_minutes.to_i + record.undertime_minutes.to_i) * hourly / 60.0

        computed = (slice_pay + night_pay + restored).round(2)

        # An overridden day is priced by the override, through the same method the
        # generator used — the computed figure is kept alongside so the payslip can
        # show what the manual entry replaced.
        total = if record.overridden?
          pay = record.override_pay(daily_rate, holiday: holidays[record.date], multipliers: multipliers)
          (pay[:base] + pay[:overtime] + pay[:night_diff]).round(2)
        else
          computed
        end

        Row.new(
          record: record, hourly_rate: hourly,
          slice_pay: slice_pay.round(2),
          night_diff_pay: night_pay.round(2),
          restored_pay: restored.round(2),
          computed_total: computed,
          total: total
        )
      end
    end
  end

  def total       = rows.sum(&:total).round(2)
  def total_worked_minutes = rows.sum(&:worked_minutes)

  # What the payroll itself says the days earned: gross less the two figures that
  # are not attributable to any single day.
  def payroll_day_earnings
    (@payroll.gross_pay.to_f - @payroll.allowance.to_f - @payroll.absent_holiday_pay.to_f).round(2)
  end

  def difference = (total - payroll_day_earnings).round(2)

  # A period can drift a centavo or two from the payroll's own rounding. A gap
  # wider than that means the payroll no longer matches its time records.
  #
  # Note what this cannot catch: shortening a day does not change gross, because
  # late/undertime is restored into pay and deducted again, so a half day still
  # grosses a whole one. Punch corrections that only move tardiness are invisible
  # here by design — it is the deduction that changes, not the earnings.
  def reconciles? = difference.abs <= 0.05
end
