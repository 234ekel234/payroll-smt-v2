require "test_helper"

class ReportsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:one)) }

  test "should get attendance calendar" do
    get attendance_report_url
    assert_response :success
  end

  test "attendance calendar renders for a specific employee and month" do
    emp = employees(:one)
    emp.daily_time_records.create!(date: Date.new(2026, 5, 4),
                                   clock_in: Time.zone.local(2026, 5, 4, 8, 0),
                                   clock_out: Time.zone.local(2026, 5, 4, 17, 0))
    get attendance_report_url(employee_id: emp.id, month: "2026-05")
    assert_response :success
    assert_match "Attendance Calendar", response.body
    assert_match emp.name, response.body
  end

  test "attendance calendar tolerates an invalid month param" do
    get attendance_report_url(month: "not-a-month")
    assert_response :success
  end

  test "should get 13th month report" do
    get thirteenth_month_report_url(year: 2026)
    assert_response :success
  end
end
