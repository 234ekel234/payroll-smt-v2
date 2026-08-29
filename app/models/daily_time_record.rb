class DailyTimeRecord < ApplicationRecord
  # Audit trail (who changed what, when)
  has_paper_trail

  belongs_to :employee
  has_many :time_slices, dependent: :destroy

  # One record per employee per day, mirroring the DB's unique index. A duplicate
  # double-counts its time slices, so the day is paid twice. The validation gives
  # the form a readable error; the index is what actually guarantees it (two
  # concurrent writers both pass validation, then one hits the constraint).
  validates :date, presence: true
  validates :date, uniqueness: {
    scope: :employee_id,
    message: "already has a time record for this employee"
  }

  # The three minute buckets a manual override can set. Declared here because the
  # validations below reference it. See the MANUAL PAY OVERRIDE section for how
  # they are applied.
  OVERRIDE_MINUTE_FIELDS = %i[
    override_regular_minutes override_overtime_minutes override_night_diff_minutes
  ].freeze

  # A manual change to pay has to carry its justification. PaperTrail records who
  # made it and when; this makes sure it also records why.
  validates :override_reason, presence: { message: "is required when overriding a day's pay" },
                              if: -> { overridden? }
  validates :override_amount, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates(*OVERRIDE_MINUTE_FIELDS,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true)

  # 0. Freeze the schedule this day was measured against, before anything slices.
  before_validation :snapshot_shift, on: :create

  # An override describes a specific set of punches. Correcting those punches
  # invalidates it, so it is discarded and the day flagged — a stale manual figure
  # must never outlive the attendance it was based on.
  before_save :discard_override_on_punch_change,
              if: -> { overridden? && (clock_in_changed? || clock_out_changed?) }

  # 1. Fix the date if it's an overnight shift
  before_validation :fix_overnight_clock_out, if: -> { clock_in && clock_out && (clock_in_changed? || clock_out_changed?) }

  # 2. Calculate the segments and totals
  before_save :process_attendance_logic, if: -> { clock_in_changed? || clock_out_changed? || date_changed? }

  # A row exists for the day but carries no usable punches — a manual entry left
  # half-filled, or an import row whose times failed to parse. There is nothing to
  # slice and nothing to pay, so payroll SKIPS these entirely rather than treating
  # the row's existence as evidence of a day worked (it used to count toward
  # days_worked and draw a full day's allowance). They are flagged instead, so the
  # gap is corrected rather than silently paid or silently dropped.
  scope :complete,   -> { where.not(clock_in: nil).where.not(clock_out: nil) }
  scope :incomplete, -> { where(clock_in: nil).or(where(clock_out: nil)) }

  INCOMPLETE_FLAG = "Incomplete".freeze

  def incomplete?
    clock_in.nil? || clock_out.nil?
  end

  # --- SHIFT SNAPSHOT ---
  # The schedule this day was measured against, frozen onto the record when it is
  # created. A time record is evidence of a day already worked, so editing a Shift
  # template or an employee's hours must never re-price it — and it would, the
  # moment the record was re-saved for any reason, because the slicer resolved the
  # schedule live from the employee. TimeSlicerService reads these, so re-slicing
  # after a clock correction still uses the schedule that was in force that day.
  #
  # Records predating the columns fall back to the employee's current schedule;
  # the migration backfilled the existing ones, so this is a safety net for rows
  # created outside the normal path. To deliberately re-price a day against a
  # corrected schedule, clear these columns and re-save.
  # Whether this record carries a snapshot at all. The fallback is per-RECORD, not
  # per-column: a nil `break_start` on a snapshotted row means "this day had no
  # break", and falling back column-by-column could not tell that apart from "not
  # snapshotted" — so adding a break to the employee later would retroactively
  # deduct one from a day worked without it.
  def shift_snapshot?
    shift_start.present? || shift_end.present? || shift_work_days.present?
  end

  def scheduled_shift_start = shift_snapshot? ? shift_start : employee&.shift_start_time
  def scheduled_shift_end   = shift_snapshot? ? shift_end   : employee&.shift_end_time
  def scheduled_break_start = shift_snapshot? ? break_start : employee&.break_start_time
  def scheduled_break_end   = shift_snapshot? ? break_end   : employee&.break_end_time
  # work_days is the one exception to the per-record rule: an EMPTY set is never a
  # legitimate schedule (Employee validates its presence), so blank always means
  # "not captured" and falling back is safe. Treating it like the break — trusting
  # a blank — would make every day a rest day.
  def scheduled_work_days = shift_work_days.presence || employee&.work_days || []

  # --- THE DAY'S PAY BASIS ---
  # `basic_rate` buys one full SCHEDULED day, so the hourly rate is the daily rate
  # divided by the paid length of that day's schedule — not a fixed eight hours.
  # An employee rostered 06:00-18:00 with an unpaid hour works 11 paid hours; at a
  # hardcoded /8 a full ordinary day paid 137.5% of their daily rate, with no
  # overtime recorded, and the payslip looked internally consistent the whole time.
  #
  # Like every other schedule value this comes from the record's own SNAPSHOT, so
  # editing a Shift template never re-prices a day already worked.

  # A standard day, used when a record carries no usable schedule at all.
  DEFAULT_PAID_MINUTES = 8 * 60

  # Paid length of this day's schedule in minutes: the shift span less the part of
  # the unpaid break that falls inside it. nil when there is no usable schedule.
  def scheduled_paid_minutes
    shift_in  = pin_to_clock(scheduled_shift_start)
    shift_out = pin_to_clock(scheduled_shift_end)
    return nil unless shift_in && shift_out

    # Strictly less-than, matching TimeSlicerService. An END EQUAL to the start is
    # a zero-length schedule, not a 24-hour one — rolling it forward would price a
    # nonsense row as a 24-hour day instead of falling back to the standard one.
    shift_out += 1.day if shift_out < shift_in # overnight shift

    paid = (((shift_out - shift_in) / 60).to_i - scheduled_break_minutes(shift_in, shift_out))
    paid.positive? ? paid : nil
  end

  # The divisor actually used for pay, with the standard day as a safety net so a
  # missing or nonsensical schedule can never divide the rate by zero.
  def paid_minutes_basis
    scheduled_paid_minutes || DEFAULT_PAID_MINUTES
  end

  # This day's hourly rate: the daily rate spread over its scheduled paid hours.
  def hourly_rate(daily_rate)
    daily_rate.to_f / (paid_minutes_basis / 60.0)
  end

  # --- MANUAL PAY OVERRIDE ---
  # A day's computed pay can be replaced by hand. Two forms, in precedence order:
  #
  #   1. `override_amount` — a flat figure for the whole day. The escape hatch,
  #      for what the rate table cannot express.
  #   2. minute overrides — regular / overtime / night-diff minutes, priced
  #      through the normal multipliers, so the rate table still governs.
  #
  # They live here rather than on the payroll or the slices because both of those
  # are rebuilt wholesale on every run and an override there would silently vanish.

  def override_minutes? = OVERRIDE_MINUTE_FIELDS.any? { |f| self[f].present? }
  def override_amount?  = override_amount.present?
  def overridden?       = override_amount? || override_minutes?

  # When minute overrides are in play, all three read from the override — a day is
  # described whole, not patched field by field, so a blank means zero rather than
  # "fall back to what was computed".
  def effective_regular_minutes
    override_minutes? ? override_regular_minutes.to_i : (total_work_minutes - overtime_minutes.to_i)
  end

  def effective_overtime_minutes
    override_minutes? ? override_overtime_minutes.to_i : overtime_minutes.to_i
  end

  def effective_night_diff_minutes
    override_minutes? ? override_night_diff_minutes.to_i : night_diff_minutes.to_i
  end

  # What an overridden day pays, and which bucket it belongs to. One definition,
  # used by PayrollGenerator when it prices the payroll and by PayrollBreakdown
  # when it explains it — so the payslip can never disagree with the payroll.
  #
  # The day's *type* comes from the calendar, not the operator: a holiday override
  # is booked as holiday pay, a rest-day override as rest-day pay. The operator
  # sets the amount, not the classification. Callers with many records to price
  # inject their caches; a caller with one day lets it look up.
  def override_pay(daily_rate, holiday: :lookup, multipliers: nil)
    holiday = Holiday.find_by(date: date) if holiday == :lookup
    rest_day = scheduled_work_days.exclude?(date.strftime("%A"))
    hourly   = hourly_rate(daily_rate)

    bucket = if holiday then :holiday_pay
    elsif rest_day      then :rest_day_pay
    else                     :basic_pay
    end

    night = (effective_night_diff_minutes / 60.0) * hourly * PayrollGenerator::NIGHT_DIFF_RATE

    if override_amount?
      return { bucket: bucket, base: override_amount.to_f, overtime: 0.0, night_diff: night }
    end

    base_pct, ot_pct = [ false, true ].map do |ot|
      code = TimeSlicerService.multiplier_code_for(
        holiday_type: holiday&.holiday_type, rest_day: rest_day, overtime: ot
      )
      record = multipliers ? multipliers[code] : PayMultiplier.find_by(code: code)
      record&.base_multiplier&.to_f || (ot ? 1.25 : 1.0)
    end

    {
      bucket: bucket,
      base: (effective_regular_minutes / 60.0) * hourly * base_pct,
      overtime: (effective_overtime_minutes / 60.0) * hourly * ot_pct,
      night_diff: night
    }
  end

  # Drops the override and records that it happened, so the day can be flagged for
  # review rather than quietly reverting to the computed figure.
  def clear_override!(mark: true)
    assign_attributes(
      override_amount: nil, override_reason: nil,
      override_regular_minutes: nil, override_overtime_minutes: nil,
      override_night_diff_minutes: nil,
      override_cleared_at: (mark ? Time.current : nil)
    )
  end

  def override_recently_cleared? = override_cleared_at.present?

  def total_work_minutes
    time_slices.map(&:minutes).sum
  end

  # Lateness left after the grace waiver — the part that is actually deducted.
  # `late_minutes` stays the true lateness so attendance reporting is honest.
  def deductible_late_minutes
    (late_minutes || 0) - (late_forgiven_minutes || 0)
  end

  private

  # Schedule columns are `time` values, so only the clock face is meaningful. Pin
  # them all to one arbitrary UTC date: we measure a span, and a shared base date
  # keeps the subtraction free of any zone or DST influence.
  def pin_to_clock(t)
    return nil unless t
    Time.utc(2000, 1, 1, t.hour, t.min, t.sec)
  end

  # Only the part of the break that falls INSIDE the shift is unpaid working time.
  # Mirrors TimeSlicerService's break normalization so the divisor and the slices
  # agree on which minutes the break actually removes.
  def scheduled_break_minutes(shift_in, shift_out)
    break_in  = pin_to_clock(scheduled_break_start)
    break_out = pin_to_clock(scheduled_break_end)
    return 0 unless break_in && break_out

    # Both comparisons are strictly less-than, exactly as TimeSlicerService
    # normalizes them. With `<=` on the second, a zero-length break (start equal
    # to end) rolled forward a full day and swallowed the rest of the shift: an
    # 08:00-17:00 day measured 240 paid minutes instead of 540, doubling the
    # hourly rate while the slicer still produced a full day of slices.
    break_in  += 1.day if break_in < shift_in
    break_out += 1.day if break_out < break_in

    overlap_start = [ break_in,  shift_in  ].max
    overlap_end   = [ break_out, shift_out ].min
    return 0 if overlap_end <= overlap_start

    ((overlap_end - overlap_start) / 60).to_i
  end

  def discard_override_on_punch_change
    clear_override!
  end

  # Copy the employee's effective schedule onto the record at creation. Only fills
  # blanks, so an explicitly-supplied snapshot (a correction, a backdated import)
  # is respected.
  def snapshot_shift
    return unless employee

    self.shift_start     ||= employee.effective_shift_start
    self.shift_end       ||= employee.effective_shift_end
    self.break_start     ||= employee.break_start_time
    self.break_end       ||= employee.break_end_time
    self.shift_work_days   = employee.work_days if shift_work_days.blank?
  end

  # Strictly less-than: a clock-out EQUAL to the clock-in is a zero-length punch
  # (a double scan, a bad import row), not an overnight shift. Rolling it forward
  # a day turned it into a 24-hour span that sliced out ~15 paid hours.
  def fix_overnight_clock_out
    if clock_out < clock_in
      self.clock_out += 1.day
    end
  end

  def process_attendance_logic
    # A record with no punches must be RESET, not skipped. Returning early here
    # left the previous run's slices and minute counters in place, so blanking a
    # clock-out — the natural way to correct a bad import — still paid the day in
    # full off the stale slices.
    summary = if clock_in && clock_out
      TimeSlicerService.new(self).run
    else
      TimeSlicerService.empty_summary
    end

    # Assign Totals
    self.late_minutes          = summary[:late_minutes]
    self.late_forgiven_minutes = summary[:late_forgiven_minutes]
    self.undertime_minutes     = summary[:undertime_minutes]
    self.overtime_minutes    = summary[:overtime_minutes]
    self.night_diff_minutes  = summary[:night_diff_minutes]
    self.holiday_minutes     = summary[:holiday_minutes]

    # REFRESH SLICES:
    # .clear removes the old slices from the association in memory.
    # Because 'dependent: :destroy' is set on the has_many, Rails will
    # delete the old records from the DB when this DTR saves.
    time_slices.clear

    summary[:slices].each do |s_data|
      time_slices.build(s_data)
    end

    self.abnormal_situation = build_abnormal_string(summary)
  end

  def build_abnormal_string(summary)
    # A missing punch is a data-entry gap, not an attendance outcome. Calling it
    # an absence would file it alongside days the employee genuinely didn't work,
    # which is exactly the confusion that let these rows get paid.
    return INCOMPLETE_FLAG if incomplete?

    issues = []
    # Only lateness that actually costs the employee is "abnormal" — a clock-in
    # inside the grace is forgiven, so it stays off the exception list.
    issues << "Late"    if deductible_late_minutes > 0
    issues << "UT"      if (undertime_minutes || 0) > 0
    issues << "OT"      if (overtime_minutes || 0) > 0
    issues << "Holiday" if (holiday_minutes || 0) > 0
    issues << "Absent"  if summary[:total_work_minutes] == 0

    issues.any? ? issues.join(", ") : nil
  end
end
