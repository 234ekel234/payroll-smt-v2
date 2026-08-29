# app/services/time_slicer_service.rb
class TimeSlicerService
  NIGHT_START_HOUR = 22
  NIGHT_END_HOUR   = 6
  LATE_GRACE_MINUTES = 5
  OVERTIME_GRACE_MINUTES = 30
  # A full day's paid work. On a rest day or holiday there is no scheduled shift,
  # so this — not shift_end — is where overtime begins.
  REGULAR_DAY_MINUTES = 8 * 60

  # The zero-work summary, also used by DailyTimeRecord to RESET a record whose
  # punches were cleared. Exposed on the class so the caller doesn't need an
  # instance (a record with no clock-in/out has nothing to slice).
  # What a day of this shape is called: `REGULAR`, `OD-OT`, `RH-RD-OT` and so on.
  # On the class because PayrollGenerator needs the same answer for a day it is
  # pricing from a manual override rather than from slices — one definition of the
  # naming rule, used by both, so the two can never drift.
  def self.multiplier_code_for(holiday_type:, rest_day:, overtime:)
    parts = []
    case holiday_type.to_s.downcase
    when "regular"                        then parts << "RH"
    when "special", "special non-working" then parts << "SNWH"
    end
    parts << "RD" if rest_day
    parts << "OT" if overtime

    if parts.empty?              then "REGULAR"
    elsif parts == [ "OT" ]      then "OD-OT"
    else                              parts.join("-")
    end
  end

  def self.empty_summary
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

  def initialize(dtr)
    @dtr = dtr
    # Deliberately no @employee: every schedule value comes from the record's own
    # snapshot (below), and holding a reference to the employee here is how the
    # live-read crept in before.
    @date = dtr.date # Reporting Date for the shift

    # 1. Normalize and sequence shift times from the record's OWN snapshot of the
    # schedule (captured at creation; see DailyTimeRecord#snapshot_shift). Reading
    # the employee live meant that editing a Shift template re-priced every past
    # day the moment its record was re-saved — a day already worked would slice
    # against a schedule that did not exist on the day.
    @shift_start = normalize_time(@dtr.scheduled_shift_start)
    @shift_end   = normalize_time(@dtr.scheduled_shift_end)

    # Handle Overnight Shifts
    if @shift_start && @shift_end && @shift_end < @shift_start
      @shift_end += 1.day
    end

    # 2. Rest Day Status (Shift-Basis) — from the snapshot too: work_days drives the
    # premium rate, so a later change to the employee's week must not reclassify a
    # day that was already worked and paid.
    @is_shift_on_rest_day = @dtr.scheduled_work_days.exclude?(@date.strftime("%A"))

    # 3. Normalize break times from the snapshot
    @break_start = normalize_time(@dtr.scheduled_break_start)
    @break_end   = normalize_time(@dtr.scheduled_break_end)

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

    raw_in = @dtr.clock_in
    c_out  = @dtr.clock_out

    # Preload holidays and multipliers once — avoids N+1 (one query per slice otherwise).
    # This must run BEFORE scheduled_work_day? below, which reads the cache. The range
    # starts at the earlier of the reporting date and the raw clock-in: a clock-in dated
    # after @date would otherwise leave @date out of the cache and silently report
    # "not a holiday".
    date_range = [ @date, raw_in.to_date ].min..(c_out.to_date + 1)
    @holidays_cache    = Holiday.where(date: date_range).index_by(&:date)
    @multipliers_cache = PayMultiplier.all.index_by(&:code)

    # On a rest day or holiday NO shift is scheduled — the employee was called in
    # specially — so the shift window must not bound the work. Clipping the clock-in
    # to shift_start silently discarded hours worked before it (a rest-day 06:00
    # start on an 08:00 shift lost two hours outright), and treating shift_end as
    # the overtime line billed a short premium shift as overtime (a 5-hour rest-day
    # evening came out entirely at RD-OT 169%). On those days the Labor Code measures
    # overtime as hours in excess of eight, which is what premium_overtime_start
    # computes. Ordinary days are unchanged: clip to shift_start, overtime past shift_end.
    premium_day = !scheduled_work_day?
    c_in = premium_day ? raw_in : [ raw_in, @shift_start ].max

    # Nothing was worked inside the shift. Clipping the clock-in to shift_start can
    # push it PAST the clock-out (a punch that both started and ended before the
    # shift), and the boundary array below is sorted — so the inverted pair would
    # come back as a positive-duration slice and pay for time never worked.
    return [] if c_out <= c_in

    # Where ordinary pay ends and overtime begins.
    ot_line = premium_day ? premium_overtime_start(c_in) : @shift_end
    qualifies_for_ot = ((c_out - ot_line) / 60).to_i > OVERTIME_GRACE_MINUTES

    # Define Boundaries for Slicing
    effective_out = qualifies_for_ot ? c_out : [ c_out, ot_line ].min
    b = [ c_in, effective_out ]

    b << @shift_start if !premium_day && @shift_start&.between?(c_in, effective_out)
    b << ot_line      if qualifies_for_ot && ot_line.between?(c_in, effective_out)
    b << @break_start if @break_start&.between?(c_in, effective_out)
    b << @break_end   if @break_end&.between?(c_in, effective_out)

    # Night boundaries and Midnight transitions. Built through in_time_zone, not
    # Date#to_time: the latter resolves in the SYSTEM zone, so on a host that isn't
    # Asia/Manila every night-differential boundary lands hours off.
    (c_in.to_date..effective_out.to_date).each do |d|
      ns = d.in_time_zone.change(hour: NIGHT_START_HOUR)
      b << ns if ns.between?(c_in, effective_out)

      # BOTH this day's 06:00 and the next day's. The night that ends on day d
      # started the evening BEFORE, so when the clock-in itself falls in the small
      # hours (a pre-dawn or rest-day early start) that evening is outside the
      # iteration range and only the next day's 06:00 was ever emitted — leaving the
      # morning uncut. The slice then ran from the small hours straight through to
      # the break, and build_slice reads the START hour, so the whole span was
      # billed as night differential: an 04:00-13:00 shift drew 240 night minutes
      # instead of 120, and a 04:00-14:00 rest day drew 480 instead of 120.
      [ d, d + 1 ].each do |nd|
        ne = nd.in_time_zone.change(hour: NIGHT_END_HOUR)
        b << ne if ne.between?(c_in, effective_out)
      end

      midnight = (d + 1).in_time_zone
      b << midnight if midnight.between?(c_in, effective_out)
    end

    sorted = b.compact.sort.uniq
    all_segments = sorted.each_cons(2).map do |s_t, e_t|
      build_slice(s_t, e_t, c_in, qualifies_for_ot, ot_line)
    end

    # Remove unpaid break segments
    all_segments.reject { |s| slice_is_break?(s[:start_time], s[:end_time]) }
  end

  # The instant at which eight PAID hours have elapsed since clocking in — the
  # overtime line on a day with no scheduled shift. Iterates because the unpaid
  # break pushes the mark later, and the extension can itself run into the break.
  # Two passes converge for a single break interval; the third is slack.
  def premium_overtime_start(c_in)
    t = c_in + REGULAR_DAY_MINUTES.minutes
    3.times do
      shortfall = REGULAR_DAY_MINUTES - paid_minutes_between(c_in, t)
      break if shortfall <= 0
      t += shortfall.minutes
    end
    t
  end

  def build_slice(start_t, end_t, actual_in, qualifies_for_ot, ot_line)
    duration = ((end_t - start_t) / 60).to_i
    current_date = start_t.to_date

    # Holiday Check
    holiday = @holidays_cache[current_date]
    h_type  = holiday ? holiday.holiday_type.to_s.downcase : "none"

    # Rest Day
    is_rest = @is_shift_on_rest_day

    # Overtime & Night Diff
    is_ot    = qualifies_for_ot && start_t >= ot_line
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
    self.class.multiplier_code_for(holiday_type: h_type, rest_day: rest, overtime: ot)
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
    # Pin the clock face from the schedule snapshot to this DTR's date in Asia/Manila.
    #
    # Through `Date#in_time_zone`, never `Date#to_time`. The latter builds midnight
    # in the SYSTEM zone, and converting that into Asia/Manila lands on the PREVIOUS
    # day whenever the host sits east of Manila — so every shift boundary for the
    # day was pinned to the wrong date and the whole day sliced against a schedule
    # that belonged to yesterday. Hosts west of Manila (or any host with
    # TZ=Asia/Manila, which docker-compose.yml supplies) happened to mask it, which
    # is exactly why it survived: it is invisible until the deploy target moves.
    # Same rule as the 22:00/06:00 night boundaries in generate_slices.
    @date.in_time_zone.change(hour: t.hour, min: t.min, sec: t.sec)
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
    self.class.empty_summary
  end
end
