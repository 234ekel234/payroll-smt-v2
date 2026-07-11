# Seeds July 2026 attendance (DailyTimeRecords) for PHARMACARE employees.
#
# Idempotent: clears any existing July 2026 DTRs for these employees first, then
# recreates them. Working days are Monday–Saturday (Sundays are rest days).
# Clock times carry realistic variation — mostly on time, with occasional
# tardiness and overtime — so payroll, the attendance calendar, and the late
# summary all have meaningful data to show.
#
# Deterministic: a fixed-seed PRNG makes re-runs produce the same pattern.

Time.zone = "Asia/Manila"

YEAR  = 2026
MONTH = 7

employees = Employee.where(company: "PHARMACARE", active: true).order(:id)

if employees.none?
  puts "  No active PHARMACARE employees found — skipping July attendance seed."
else
  period = Date.new(YEAR, MONTH, 1)..Date.new(YEAR, MONTH, -1)
  work_days = period.reject { |d| d.sunday? }

  employees.each_with_index do |employee, idx|
    # One PRNG per employee, seeded off its id, for stable-but-varied patterns.
    rng = Random.new(employee.id * 100 + MONTH)

    DailyTimeRecord.where(employee: employee, date: period).destroy_all

    created = 0
    work_days.each do |date|
      roll = rng.rand

      # ~7% absent — no record for the day.
      next if roll < 0.07

      # Clock-in: usually 08:00 (a touch early), sometimes late past the 5-min grace.
      if roll < 0.25
        in_min = rng.rand(8..40)            # late by 8–40 min
      else
        in_min = -rng.rand(0..3)            # 0–3 min early / on time
      end
      clock_in = Time.zone.local(YEAR, MONTH, date.day, 8, 0) + in_min.minutes

      # Clock-out: usually 17:00, sometimes overtime past the 30-min grace.
      out_extra = roll > 0.85 ? rng.rand(31..90) : rng.rand(-2..3)
      clock_out = Time.zone.local(YEAR, MONTH, date.day, 17, 0) + out_extra.minutes

      # Saving triggers TimeSlicerService, which computes slices + late_minutes.
      DailyTimeRecord.create!(employee: employee, date: date, clock_in: clock_in, clock_out: clock_out)
      created += 1
    end

    puts "  #{employee.name}: #{created} DTRs seeded for #{Date::MONTHNAMES[MONTH]} #{YEAR} (#{work_days.size} work days)"
  end
end
