require "test_helper"

class TimeSlicerServiceTest < ActiveSupport::TestCase
  def setup
    # Seed the multipliers needed by the service
    PayMultiplier.find_or_create_by!(code: "REGULAR")  { |m| m.name = "Regular";  m.base_multiplier = 1.0;  m.rest_day = false; m.overtime = false }
    PayMultiplier.find_or_create_by!(code: "OD-OT")    { |m| m.name = "Overtime"; m.base_multiplier = 1.25; m.rest_day = false; m.overtime = true  }
    PayMultiplier.find_or_create_by!(code: "RD")        { |m| m.name = "Rest Day"; m.base_multiplier = 1.30; m.rest_day = true;  m.overtime = false }
    PayMultiplier.find_or_create_by!(code: "RH")        { |m| m.name = "Regular Holiday"; m.base_multiplier = 2.0; m.rest_day = false; m.overtime = false }
    PayMultiplier.find_or_create_by!(code: "RD-OT")    { |m| m.name = "Rest Day OT"; m.base_multiplier = 1.69; m.rest_day = true;  m.overtime = true;  m.holiday_type = "none" }
    PayMultiplier.find_or_create_by!(code: "RH-OT")    { |m| m.name = "Regular Holiday OT"; m.base_multiplier = 2.6; m.rest_day = false; m.overtime = true; m.holiday_type = "regular" }

    @employee = Employee.create!(
      name: "Test Worker",
      person_id: "TST001",
      basic_rate: 800.0,
      shift_start: "08:00:00",
      shift_end: "17:00:00",
      break_start: "12:00:00",
      break_end: "13:00:00",
      work_days: Date::DAYNAMES[1..5]
    )
  end

  def make_dtr(date:, clock_in:, clock_out:)
    # Build without callbacks so we control the slicing
    dtr = DailyTimeRecord.new(employee: @employee, date: date)
    dtr.clock_in  = Time.zone.parse("#{date} #{clock_in}")
    dtr.clock_out = Time.zone.parse("#{date} #{clock_out}")
    dtr
  end

  test "regular shift produces basic slices only" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    assert result[:overtime_minutes].zero?, "expected no OT"
    assert result[:night_diff_minutes].zero?, "expected no night diff"
    assert_equal 480, result[:total_work_minutes], "8h shift minus 1h break = 480 min"
  end

  test "late arrival reduces work minutes and sets late_minutes" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:30", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    assert result[:late_minutes] > 0, "expected late minutes"
    assert result[:total_work_minutes] < 480
  end

  test "lateness within the grace is recorded but fully forgiven" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:05", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    # The lateness is reported truthfully — zeroing it here would silently dock
    # the employee, since the minutes are already missing from the paid slices.
    assert_equal 5, result[:late_minutes]
    assert_equal 5, result[:late_forgiven_minutes]
    assert_equal 475, result[:total_work_minutes]
  end

  test "lateness past the grace forgives nothing" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:06", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 6, result[:late_minutes]
    assert_equal 0, result[:late_forgiven_minutes], "the 6th minute costs all 6"
  end

  test "undertime has no grace to forgive" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "16:58")
    result = TimeSlicerService.new(dtr).run

    assert_equal 2, result[:undertime_minutes]
    assert_equal 0, result[:late_forgiven_minutes]
  end

  test "early clock-out sets undertime_minutes" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "16:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 60, result[:undertime_minutes]
    assert_equal 420, result[:total_work_minutes]
  end

  test "undertime has no grace period and counts from the first minute" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "16:55")
    result = TimeSlicerService.new(dtr).run

    assert_equal 5, result[:undertime_minutes]
  end

  test "undertime excludes the unpaid break" do
    # Out at 11:00 — the raw gap to 17:00 is 360 min, but the 12:00-13:00 break
    # was never paid, so only 300 paid minutes were actually lost.
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "11:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 300, result[:undertime_minutes]
    assert_equal 180, result[:total_work_minutes]
  end

  test "late excludes the unpaid break" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "14:00", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 300, result[:late_minutes]
    assert_equal 180, result[:total_work_minutes]
  end

  test "late plus undertime equals the paid minutes lost" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "09:00", clock_out: "16:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 60, result[:late_minutes]
    assert_equal 60, result[:undertime_minutes]
    assert_equal 480 - result[:late_minutes] - result[:undertime_minutes],
                 result[:total_work_minutes]
  end

  test "overtime past shift end produces no undertime" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "18:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 0, result[:undertime_minutes]
  end

  test "a punch entirely before the shift pays nothing and forfeits the day" do
    # Clipping clock-in to shift_start pushes it past clock-out; the sorted boundary
    # pair used to come back as a positive slice and pay for 07:00-08:00.
    dtr = make_dtr(date: "2026-05-05", clock_in: "06:00", clock_out: "07:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 0, result[:total_work_minutes], "must not pay for time outside the shift"
    assert_empty result[:slices]
    assert_equal 0, result[:late_minutes]
    assert_equal 480, result[:undertime_minutes], "whole scheduled day forfeited, never more"
  end

  test "late is capped at the scheduled day when clocking in after shift end" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "20:00", clock_out: "21:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 480, result[:late_minutes], "capped at the 480-minute day, not 660"
    assert_equal 0, result[:undertime_minutes], "late already covers the whole shift"
  end

  test "undertime is capped at the scheduled day" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "06:00", clock_out: "06:30")
    result = TimeSlicerService.new(dtr).run

    assert_equal 480, result[:undertime_minutes]
  end

  test "holiday guard still applies when the punch is dated after the record" do
    # The holiday cache is keyed off the clock-in date; the DTR's own date has to
    # stay in range or the rest-day/holiday guard silently misses it.
    Holiday.create!(name: "Test Holiday", date: Date.parse("2026-05-05"), holiday_type: "regular")
    dtr = DailyTimeRecord.new(employee: @employee, date: Date.parse("2026-05-05"))
    dtr.clock_in  = Time.zone.parse("2026-05-06 09:00")
    dtr.clock_out = Time.zone.parse("2026-05-06 16:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 0, result[:late_minutes]
    assert_equal 0, result[:undertime_minutes]
  end

  test "rest day work logs no late or undertime" do
    # Saturday — outside work_days, so there is no scheduled salary to restore.
    dtr = make_dtr(date: "2026-05-09", clock_in: "10:00", clock_out: "15:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 0, result[:late_minutes]
    assert_equal 0, result[:undertime_minutes]
  end

  test "holiday work logs no late or undertime" do
    Holiday.create!(name: "Test Holiday", date: Date.parse("2026-05-05"), holiday_type: "regular")
    dtr = make_dtr(date: "2026-05-05", clock_in: "10:00", clock_out: "15:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 0, result[:late_minutes]
    assert_equal 0, result[:undertime_minutes]
  end

  test "overtime requires more than 30 minutes past shift end" do
    # 30 min past — should NOT qualify
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "17:30")
    result = TimeSlicerService.new(dtr).run
    assert_equal 0, result[:overtime_minutes]

    # 31 min past — should qualify
    dtr2 = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "17:31")
    result2 = TimeSlicerService.new(dtr2).run
    assert result2[:overtime_minutes] > 0
  end

  test "hours from 10pm to 6am are flagged as night differential" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "22:00", clock_out: "23:00")
    result = TimeSlicerService.new(dtr).run

    assert result[:night_diff_minutes] > 0
  end

  test "early clock-in is clipped to shift start" do
    dtr = make_dtr(date: "2026-05-05", clock_in: "07:00", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    # Should not earn extra pay for the hour before shift starts
    assert_equal 480, result[:total_work_minutes]
  end

  test "returns empty summary when no shift is configured" do
    @employee.update_columns(shift_start: nil, shift_end: nil)
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 0, result[:total_work_minutes]
    assert_empty result[:slices]
  end

  test "holiday slices are tagged with holiday flag" do
    Holiday.create!(name: "Test Holiday", date: Date.parse("2026-05-05"), holiday_type: "regular")
    dtr = make_dtr(date: "2026-05-05", clock_in: "08:00", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    assert result[:slices].any? { |s| s[:holiday] }, "expected holiday-tagged slices"
  end

  # --- PREMIUM DAYS (rest day / holiday) ---
  # On these days no shift is scheduled, so the shift window must not bound the
  # work. Using shift_start to clip discarded real hours; using shift_end as the
  # overtime line billed short premium shifts as overtime. Both are measured
  # against eight PAID hours from the actual clock-in instead.
  #
  # REST_DAY is a Saturday; the employee works Mon-Fri.
  REST_DAY = "2026-05-09"
  WORK_DAY = "2026-05-05"

  test "rest day pays work that starts before the notional shift start" do
    # 06:00-15:00 is 9 hours, 8 of them paid once the break comes out. Clipping to
    # the 08:00 shift start used to throw away the first two hours entirely.
    dtr = make_dtr(date: REST_DAY, clock_in: "06:00", clock_out: "15:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 480, result[:total_work_minutes]
    assert_equal 0, result[:overtime_minutes], "eight paid hours is not overtime"
    assert result[:slices].all? { |s| s[:multiplier_code] == "RD" }, "expected plain rest-day rate"
  end

  test "a short rest-day shift after the notional shift end is not overtime" do
    # Five evening hours. Every minute falls past the 17:00 shift end, which used
    # to make the whole shift RD-OT at 169% instead of the plain 130%.
    dtr = make_dtr(date: REST_DAY, clock_in: "18:00", clock_out: "23:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 300, result[:total_work_minutes]
    assert_equal 0, result[:overtime_minutes]
    assert result[:slices].all? { |s| s[:multiplier_code] == "RD" }
  end

  test "rest-day overtime begins after eight paid hours" do
    dtr = make_dtr(date: REST_DAY, clock_in: "08:00", clock_out: "20:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 660, result[:total_work_minutes]
    assert_equal 180, result[:overtime_minutes], "only the hours past eight are OT"
    assert_equal 480, result[:slices].reject { |s| s[:overtime] }.sum { |s| s[:minutes] }
    assert result[:slices].any? { |s| s[:multiplier_code] == "RD-OT" }
  end

  test "holiday pays work that starts before the notional shift start" do
    Holiday.create!(name: "Independence Day", date: Date.parse(WORK_DAY), holiday_type: "regular")
    dtr = make_dtr(date: WORK_DAY, clock_in: "06:00", clock_out: "15:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 480, result[:total_work_minutes]
    assert_equal 0, result[:overtime_minutes]
    assert result[:slices].all? { |s| s[:multiplier_code] == "RH" }
  end

  test "a short holiday shift after the notional shift end is not overtime" do
    Holiday.create!(name: "Independence Day", date: Date.parse(WORK_DAY), holiday_type: "regular")
    dtr = make_dtr(date: WORK_DAY, clock_in: "18:00", clock_out: "23:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 300, result[:total_work_minutes]
    assert_equal 0, result[:overtime_minutes]
    assert result[:slices].all? { |s| s[:multiplier_code] == "RH" }
  end

  test "an ordinary work day still clips an early clock-in to the shift start" do
    # The premium-day exemption must not leak into scheduled days: arriving early
    # on a work day is unpaid, as before.
    dtr = make_dtr(date: WORK_DAY, clock_in: "06:00", clock_out: "17:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 480, result[:total_work_minutes]
    assert_equal 0, result[:overtime_minutes]
  end

  test "a pre-dawn start is cut at 06:00 and only the dark hours draw night diff" do
    # The night that ENDS at 06:00 began the evening before, which is outside the
    # boundary loop's range when the clock-in is itself in the small hours — so only
    # the NEXT day's 06:00 was emitted and the morning went uncut. build_slice reads
    # the start hour, so one slice running 04:00 straight through to the break was
    # billed as night differential end to end.
    dawn = Employee.create!(
      name: "Dawn Worker", person_id: "TST002", basic_rate: 800.0,
      shift_start: "04:00:00", shift_end: "13:00:00",
      break_start: "08:00:00", break_end: "09:00:00",
      work_days: Date::DAYNAMES
    )
    dtr = DailyTimeRecord.new(employee: dawn, date: Date.parse(WORK_DAY))
    dtr.clock_in  = Time.zone.parse("#{WORK_DAY} 04:00")
    dtr.clock_out = Time.zone.parse("#{WORK_DAY} 13:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 120, result[:night_diff_minutes], "only 04:00-06:00 is night, not the whole morning"
    assert_equal 480, result[:total_work_minutes]
  end

  test "a rest day starting before dawn draws night diff only until 06:00" do
    dtr = make_dtr(date: REST_DAY, clock_in: "04:00", clock_out: "14:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 120, result[:night_diff_minutes], "04:00-06:00, not the full 04:00-12:00 span"
    assert_equal 540, result[:total_work_minutes]
  end

  test "a shift spanning midnight into morning splits at 06:00" do
    dtr = make_dtr(date: REST_DAY, clock_in: "00:30", clock_out: "09:00")
    result = TimeSlicerService.new(dtr).run

    assert_equal 330, result[:night_diff_minutes], "00:30-06:00"
  end

  test "an overnight shift still counts night diff across the whole dark span" do
    # The regression guard for the fix above: adding this day's 06:00 must not
    # disturb the case that already worked.
    night = Employee.create!(
      name: "Night Worker", person_id: "TST003", basic_rate: 800.0,
      shift_start: "22:00:00", shift_end: "07:00:00",
      break_start: "02:00:00", break_end: "03:00:00",
      work_days: Date::DAYNAMES
    )
    dtr = DailyTimeRecord.new(employee: night, date: Date.parse(WORK_DAY))
    dtr.clock_in  = Time.zone.parse("#{WORK_DAY} 22:00")
    dtr.clock_out = Time.zone.parse("#{WORK_DAY} 07:00") + 1.day
    result = TimeSlicerService.new(dtr).run

    assert_equal 420, result[:night_diff_minutes], "22:00-06:00 less the 02:00-03:00 break"
    assert_equal 480, result[:total_work_minutes]
  end

  test "overtime past the grace pays every minute past the line, not just the excess" do
    dtr = make_dtr(date: WORK_DAY, clock_in: "08:00", clock_out: "17:31")
    result = TimeSlicerService.new(dtr).run

    assert_equal 31, result[:overtime_minutes], "the grace is a threshold, not a deduction"
    assert_equal 511, result[:total_work_minutes]
  end

  test "overtime inside the grace is unpaid, not merely unlabelled" do
    dtr = make_dtr(date: WORK_DAY, clock_in: "08:00", clock_out: "17:30")
    result = TimeSlicerService.new(dtr).run

    assert_equal 0, result[:overtime_minutes]
    assert_equal 480, result[:total_work_minutes], "the sub-grace minutes are dropped"
  end

  test "premium-day overtime uses the same 30-minute grace" do
    assert_equal 0,  TimeSlicerService.new(make_dtr(date: REST_DAY, clock_in: "08:00", clock_out: "17:30")).run[:overtime_minutes]
    assert_equal 31, TimeSlicerService.new(make_dtr(date: REST_DAY, clock_in: "08:00", clock_out: "17:31")).run[:overtime_minutes]
  end

  test "late and undertime together always account for exactly the paid day" do
    # The peso add-back and the matching deduction both key off these counts, so
    # late + undertime + worked must equal the 480-minute scheduled day exactly.
    [ [ "08:00", "12:30" ], [ "08:00", "13:00" ], [ "08:00", "08:01" ], [ "12:30", "17:00" ], [ "09:00", "16:00" ] ].each do |cin, cout|
      r = TimeSlicerService.new(make_dtr(date: WORK_DAY, clock_in: cin, clock_out: cout)).run
      assert_equal 480, r[:late_minutes] + r[:undertime_minutes] + r[:total_work_minutes],
                   "#{cin}-#{cout} did not account for the whole paid day"
    end
  end

  test "night differential boundaries hold when the system zone is not Manila" do
    # The boundaries were built with Date#to_time, which resolves in the SYSTEM
    # zone rather than Time.zone — on a UTC host every 22:00/06:00 cut landed
    # eight hours off. 18:00-23:00 has exactly one night hour.
    dtr = make_dtr(date: REST_DAY, clock_in: "18:00", clock_out: "23:00")

    with_system_zone("UTC") do
      result = TimeSlicerService.new(dtr).run
      assert_equal 60, result[:night_diff_minutes]
    end
  end

  test "shift boundaries hold when the system zone is EAST of Manila" do
    # normalize_time built the day through Date#to_time — midnight in the SYSTEM
    # zone. Converted into Asia/Manila that lands on the PREVIOUS day whenever the
    # host is east of Manila, so every shift boundary was pinned to the wrong date
    # and the day sliced against yesterday's schedule. Hosts west of Manila (and
    # anything with TZ=Asia/Manila) mask it entirely, which is why it survived.
    dtr = make_dtr(date: WORK_DAY, clock_in: "08:00", clock_out: "17:00")

    # Every zone here is ahead of +08:00, so each one reproduced the old failure.
    %w[Asia/Tokyo Australia/Sydney Pacific/Auckland].each do |zone|
      with_system_zone(zone) do
        result = TimeSlicerService.new(dtr).run

        assert_equal 480, result[:total_work_minutes], "#{zone}: a full 8h day, break excluded"
        assert_equal 0, result[:late_minutes],      "#{zone}: an on-time arrival is not late"
        assert_equal 0, result[:undertime_minutes], "#{zone}: a full day is not undertime"
        assert_equal 0, result[:overtime_minutes],  "#{zone}: a full day is not overtime"
      end
    end
  end

  test "the whole paid day is still accounted for on a host east of Manila" do
    # The sharper symptom: with the shift pinned to the wrong date, clock_in sits
    # a full day after shift_end, so the tardiness clamps collapse and the day
    # stops adding up.
    with_system_zone("Pacific/Auckland") do
      r = TimeSlicerService.new(make_dtr(date: WORK_DAY, clock_in: "09:00", clock_out: "16:00")).run

      assert_equal 60, r[:late_minutes]
      assert_equal 60, r[:undertime_minutes]
      assert_equal 480, r[:late_minutes] + r[:undertime_minutes] + r[:total_work_minutes]
    end
  end

  def with_system_zone(zone)
    original = ENV["TZ"]
    ENV["TZ"] = zone
    yield
  ensure
    ENV["TZ"] = original
  end
end
