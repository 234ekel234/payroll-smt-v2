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
    :record, :hourly_rate, :slice_pay, :night_diff_pay, :restored_pay, :total,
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
  end

  def initialize(payroll)
    @payroll = payroll
  end

  def rows
    @rows ||= begin
      records = @payroll.daily_time_records.includes(:time_slices).sort_by(&:date)
      daily_rate = @payroll.daily_rate.to_f

      records.map do |record|
        hourly = record.hourly_rate(daily_rate)
        slices = record.time_slices

        slice_pay = slices.sum { |s| s.pay.to_f }
        night_pay = slices.select(&:night_diff)
                          .sum { |s| (s.minutes.to_i / 60.0) * hourly * PayrollGenerator::NIGHT_DIFF_RATE }
        # Late and undertime are restored into pay and deducted again as the
        # "Late / UT" line, so the day's gross contribution includes them.
        restored = (record.late_minutes.to_i + record.undertime_minutes.to_i) * hourly / 60.0

        Row.new(
          record: record, hourly_rate: hourly,
          slice_pay: slice_pay.round(2),
          night_diff_pay: night_pay.round(2),
          restored_pay: restored.round(2),
          total: (slice_pay + night_pay + restored).round(2)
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

  # Slice pay is written per slice by the generator and rounded there, so a period
  # can drift a centavo or two from the payroll's own rounding. A gap wider than
  # that means the payroll no longer matches its time records — regenerate.
  def reconciles? = difference.abs <= 0.05
end
