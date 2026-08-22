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

  # 0. Freeze the schedule this day was measured against, before anything slices.
  before_validation :snapshot_shift, on: :create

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
