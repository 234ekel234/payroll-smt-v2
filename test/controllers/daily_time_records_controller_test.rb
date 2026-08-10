require "test_helper"

class DailyTimeRecordsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:one))
    @daily_time_record = daily_time_records(:one)
  end

  test "should get index" do
    get daily_time_records_url
    assert_response :success
  end

  # --- Status filters ---
  # abnormal_situation is a comma-joined list ("Late, OT"), so these match on
  # content. The filters used to compare against "Absence", a string
  # build_abnormal_string never writes ("Absent"), and so matched nothing at all.
  def seed_statuses
    employee = Employee.create!(name: "Filter Subject", person_id: "TFIL001", basic_rate: 500,
                               shift_start: "08:00:00", shift_end: "17:00:00",
                               work_days: Date::DAYNAMES)
    on_time = DailyTimeRecord.create!(employee: employee, date: Date.new(2028, 1, 3),
                                      clock_in: Time.zone.local(2028, 1, 3, 8, 0),
                                      clock_out: Time.zone.local(2028, 1, 3, 17, 0))
    late    = DailyTimeRecord.create!(employee: employee, date: Date.new(2028, 1, 4),
                                      clock_in: Time.zone.local(2028, 1, 4, 9, 0),
                                      clock_out: Time.zone.local(2028, 1, 4, 17, 0))
    missing = DailyTimeRecord.create!(employee: employee, date: Date.new(2028, 1, 5))

    [ on_time, late, missing ]
  end

  test "the Incomplete filter finds records missing a punch" do
    _on_time, _late, missing = seed_statuses

    get daily_time_records_url(status: "Incomplete", start_date: "2028-01-01", end_date: "2028-01-31")
    assert_response :success
    assert_select "tbody tr", count: 1
    assert_match "Incomplete", response.body
    assert_equal "Incomplete", missing.reload.abnormal_situation
  end

  test "the Abnormal filter finds flagged days but not the data-entry gaps" do
    seed_statuses

    get daily_time_records_url(status: "Abnormal", start_date: "2028-01-01", end_date: "2028-01-31")
    assert_response :success
    assert_select "tbody tr", count: 1, message: "only the late day is abnormal"
  end

  test "the Normal filter finds only unflagged days" do
    seed_statuses

    get daily_time_records_url(status: "Normal", start_date: "2028-01-01", end_date: "2028-01-31")
    assert_response :success
    assert_select "tbody tr", count: 1, message: "only the on-time day is normal"
  end

  test "should get new" do
    get new_daily_time_record_url
    assert_response :success
  end

  # A day the fixtures don't already occupy — an employee may only have one
  # record per date, so reusing the fixture's own date would be a duplicate.
  FREE_DATE = Date.new(2026, 4, 1)

  test "should create daily_time_record" do
    assert_difference("DailyTimeRecord.count") do
      post daily_time_records_url, params: { daily_time_record: { abnormal_situation: @daily_time_record.abnormal_situation, clock_in: @daily_time_record.clock_in, clock_out: @daily_time_record.clock_out, date: FREE_DATE, employee_id: @daily_time_record.employee_id, night_diff_minutes: @daily_time_record.night_diff_minutes, overtime_minutes: @daily_time_record.overtime_minutes } }
    end

    assert_redirected_to daily_time_record_url(DailyTimeRecord.last)
  end

  test "does not create a second record for a day the employee already has" do
    assert_no_difference("DailyTimeRecord.count") do
      post daily_time_records_url, params: { daily_time_record: { clock_in: @daily_time_record.clock_in, clock_out: @daily_time_record.clock_out, date: @daily_time_record.date, employee_id: @daily_time_record.employee_id } }
    end

    assert_response :unprocessable_entity
  end

  test "should show daily_time_record" do
    get daily_time_record_url(@daily_time_record)
    assert_response :success
  end

  test "should get edit" do
    get edit_daily_time_record_url(@daily_time_record)
    assert_response :success
  end

  test "should update daily_time_record" do
    patch daily_time_record_url(@daily_time_record), params: { daily_time_record: { abnormal_situation: @daily_time_record.abnormal_situation, clock_in: @daily_time_record.clock_in, clock_out: @daily_time_record.clock_out, date: @daily_time_record.date, employee_id: @daily_time_record.employee_id, night_diff_minutes: @daily_time_record.night_diff_minutes, overtime_minutes: @daily_time_record.overtime_minutes } }
    assert_redirected_to daily_time_record_url(@daily_time_record)
  end

  test "should destroy daily_time_record" do
    assert_difference("DailyTimeRecord.count", -1) do
      delete daily_time_record_url(@daily_time_record)
    end

    assert_redirected_to daily_time_records_url
  end
end
