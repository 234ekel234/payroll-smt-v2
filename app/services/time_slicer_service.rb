# app/services/time_slicer_service.rb
class TimeSlicerService
  NIGHT_START_HOUR = 22
  NIGHT_END_HOUR   = 6
  LATE_GRACE_MINUTES = 5
  OVERTIME_GRACE_MINUTES = 30

  def initialize(dtr)
    @dtr = dtr
    @employee = dtr.employee
    @date = dtr.date # Reporting Date for the shift

    # 1. Normalize and sequence shift times using effective helpers
    # These check the Shift Template first, then fall back to individual columns
    @shift_start = normalize_time(@employee.shift_start_time)
    @shift_end   = normalize_time(@employee.shift_end_time)

    # Handle Overnight Shifts
    if @shift_start && @shift_end && @shift_end < @shift_start
      @shift_end += 1.day
    end

    # 2. Rest Day Status (Shift-Basis)
    @is_shift_on_rest_day = @employee.work_days.exclude?(@date.strftime("%A"))

    # 3. Normalize break times from Template or Employee
    @break_start = normalize_time(@employee.break_start_time)
    @break_end   = normalize_time(@employee.break_end_time)

    if @break_start && @break_end
      @break_start += 1.day if @shift_start && @break_start < @shift_start
      @break_end   += 1.day if @break_end < @break_start
    end
  end

  def run
    # Safety Guard: If no schedule exists, return 0s to avoid crashes
    return empty_summary unless @shift_start && @shift_end

    slices = generate_slices
    summarize(slices)
  end

  private

  def generate_slices
    return [] unless @dtr.clock_in && @dtr.clock_out

    c_in  = [ @dtr.clock_in, @shift_start ].max
    c_out = @dtr.clock_out

    # Nothing was worked inside the shift. Clipping the clock-in to shift_start can
    # push it PAST the clock-out (a punch that both started and ended before the
    # shift), and the boundary array below is sorted — so the inverted pair would
    # come back as a positive-duration slice and pay for time never worked.
    return [] if c_out <= c_in

    # Preload holidays and multipliers once — avoids N+1 (one query per slice otherwise)
    # The range starts at the reporting date, not c_in: holiday_on_date? reads this
    # cache, and a clock-in dated after @date would otherwise leave @date out of it
    # and silently report "not a holiday".
    date_range = [ @date, c_in.to_date ].min..(c_out.to_date + 1)
    @holidays_cache    = Holiday.where(date: date_range).index_by(&:date)
    @multipliers_cache = PayMultiplier.all.index_by(&:code)

    # Determine if Overtime qualifies
    minutes_past_shift = ((c_out - @shift_end) / 60).to_i
    qualifies_for_ot = minutes_past_shift > OVERTIME_GRACE_MINUTES

    # Define Boundaries for Slicing
    effective_out = qualifies_for_ot ? c_out : [ c_out, @shift_end ].min
    b = [ c_in, effective_out ]

    b << @shift_start if @shift_start&.between?(c_in, effective_out)
    b << @shift_end   if qualifies_for_ot && @shift_end.between?(c_in, effective_out)
    b << @break_start if @break_start&.between?(c_in, effective_out)
    b << @break_end   if @break_end&.between?(c_in, effective_out)

    # Night boundaries and Midnight transitions
    (c_in.to_date..effective_out.to_date).each do |d|
      ns = d.to_time.change(hour: NIGHT_START_HOUR)
      ne = (d + 1.day).to_time.change(hour: NIGHT_END_HOUR)
      b << ns if ns.between?(c_in, effective_out)
      b << ne if ne.between?(c_in, effective_out)
      midnight = (d + 1.day).to_time.midnight
      b << midnight if midnight.between?(c_in, effective_out)
    end

    sorted = b.compact.sort.uniq
    all_segments = sorted.each_cons(2).map do |s_t, e_t|
      build_slice(s_t, e_t, c_in, qualifies_for_ot)
    end

    # Remove unpaid break segments
    all_segments.reject { |s| slice_is_break?(s[:start_time], s[:end_time]) }
  end

  def build_slice(start_t, end_t, actual_in, qualifies_for_ot)
    duration = ((end_t - start_t) / 60).to_i
    current_date = start_t.to_date

    # Holiday Check
    holiday = @holidays_cache[current_date]
    h_type  = holiday ? holiday.holiday_type.to_s.downcase : "none"

    # Rest Day
    is_rest = @is_shift_on_rest_day

    # Overtime & Night Diff
    is_ot    = qualifies_for_ot && start_t >= @shift_end
    is_night = start_t.hour >= NIGHT_START_HOUR || start_t.hour < NIGHT_END_HOUR

    # Multiplier
    multiplier_code = build_multiplier_code(h_type, is_rest, is_ot)
    pay_multiplier  = @multipliers_cache[multiplier_code]
    base_rate = pay_multiplier ? pay_multiplier.base_multiplier.to_f : 1.0

    {
      start_time: start_t,
      end_time: end_t,
      minutes: duration,
      night_diff: is_night,
      overtime: is_ot,
      rest_day: is_rest,
      holiday: h_type != "none",
      multiplier_code: multiplier_code,
      multiplier_name: pay_multiplier&.name || multiplier_code.humanize,
      multiplier_percent: (base_rate * 100.0),
      late: (start_t == actual_in) ? calculate_late(actual_in) : 0
    }
  end

  def build_multiplier_code(h_type, rest, ot)
    code_parts = []
    case h_type
    when "regular"
      code_parts << "RH"
    when "special", "special non-working"
      code_parts << "SNWH"
    end
    code_parts << "RD" if rest
    code_parts << "OT" if ot

    if code_parts.empty?
      "REGULAR"
    elsif code_parts == [ "OT" ]
      "OD-OT"
    else
      code_parts.join("-")
    end
  end

  def slice_is_break?(s_t, e_t)
    return false unless @break_start && @break_end
    midpoint = s_t + (e_t - s_t) / 2
    midpoint.between?(@break_start, @break_end)
  end

  # --- TARDINESS ---
  # Late and undertime both measure PAID minutes the employee was scheduled for but
  # did not work. PayrollGenerator adds their peso value back into basic_pay and
  # deducts the same amount as a "Late / UT" line, so the count here must equal the
  # paid minutes actually lost — no more, no less. Two consequences:
  #   * the unpaid break is excluded (those minutes were never paid to begin with)
  #   * rest days and holidays return 0 — there is no scheduled salary to restore,
  #     and inflating gross on those days would inflate the SSS base for hours that
  #     were never owed. Premium work is simply paid for the hours actually worked.

  # Both are clamped to the shift window. Without the clamp a punch outside the
  # shift entirely — a misfiled night-shift row, or a template changed after
  # import — measures the gap from the far side of the shift and reports more
  # forfeited minutes than the day contains (a 20:00 clock-in on an 8–17 shift
  # logged 660 of a 480-minute day), inflating gross and the SSS base with it.
  # Clamped, each caps at the full scheduled day, and the two can never overlap.

  # The TRUE lateness — the grace is applied separately, by forgiven_late_minutes.
  # Zeroing here would silently dock the employee: pay is minute-based, so the late
  # clock-in has already shrunk basic_pay, and reporting 0 only suppresses the
  # restore + deduction (which cancel), leaving the shortfall unexplained.
  def calculate_late(actual_in)
    return 0 unless @shift_start && actual_in
    return 0 unless scheduled_work_day?

    arrival = [ actual_in, @shift_end ].min
    return 0 if arrival <= @shift_start

    paid_minutes_between(@shift_start, arrival)
  end

  # The portion of the lateness the grace waives. Within grace the whole lateness
  # is forgiven — the generator restores those minutes into basic_pay and does NOT
  # deduct them, so the employee is genuinely paid the full day. Past the threshold
  # nothing is waived: the 6th late minute costs all 6.
  def forgiven_late_minutes(late)
    late <= LATE_GRACE_MINUTES ? late : 0
  end

  # No grace period here, unlike late: leaving early is a choice, so every minute
  # short of shift end counts from the first one.
  def calculate_undertime(actual_out)
    return 0 unless @shift_end && actual_out
    return 0 unless scheduled_work_day?

    departure = [ actual_out, @shift_start ].max
    return 0 if departure >= @shift_end

    paid_minutes_between(departure, @shift_end)
  end

  # Minutes between two points, less any overlap with the unpaid break.
  def paid_minutes_between(from, to)
    return 0 if to <= from
    (((to - from) / 60).to_i - break_overlap_minutes(from, to))
  end

  def break_overlap_minutes(from, to)
    return 0 unless @break_start && @break_end

    overlap_start = [ from, @break_start ].max
    overlap_end   = [ to,   @break_end   ].min
    return 0 if overlap_end <= overlap_start

    ((overlap_end - overlap_start) / 60).to_i
  end

  # A day the employee is scheduled to work at ordinary rates — the only kind of day
  # where a "whole scheduled salary" exists to be restored.
  def scheduled_work_day?
    !@is_shift_on_rest_day && !holiday_on_date?
  end

  def holiday_on_date?
    return @holiday_on_date if defined?(@holiday_on_date)
    @holiday_on_date = @holidays_cache ? @holidays_cache.key?(@date) : Holiday.exists?(date: @date)
  end

  def normalize_time(t)
    return nil unless t
    # Pin the time from the template/column to the specific DTR date in Asia/Manila
    @date.to_time.in_time_zone.change(hour: t.hour, min: t.min, sec: t.sec)
  end

  def summarize(slices)
    late = calculate_late(@dtr.clock_in)

    {
      total_work_minutes: slices.sum { |s| s[:minutes] },
      late_minutes: late,
      late_forgiven_minutes: forgiven_late_minutes(late),
      undertime_minutes: calculate_undertime(@dtr.clock_out),
      overtime_minutes: slices.select { |s| s[:overtime] }.sum { |s| s[:minutes] },
      night_diff_minutes: slices.select { |s| s[:night_diff] }.sum { |s| s[:minutes] },
      holiday_minutes: slices.select { |s| s[:holiday] }.sum { |s| s[:minutes] },
      slices: slices
    }
  end

  def empty_summary
    {
      total_work_minutes: 0,
      late_minutes: 0,
      late_forgiven_minutes: 0,
      undertime_minutes: 0,
      overtime_minutes: 0,
      night_diff_minutes: 0,
      holiday_minutes: 0,
      slices: []
    }
  end
end
