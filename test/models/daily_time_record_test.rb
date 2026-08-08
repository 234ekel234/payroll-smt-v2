require "test_helper"

class DailyTimeRecordTest < ActiveSupport::TestCase
  # One employee, one record per day. A duplicate double-counts its time slices,
  # so PayrollGenerator pays the day twice and days_worked is inflated.
  setup do
    @employee = Employee.create!(name: "DTR Uniqueness", person_id: "TDTR001", basic_rate: 500)
    @date = Date.new(2026, 3, 10)
  end

  def record_for(date = @date, employee: @employee)
    DailyTimeRecord.new(
      employee: employee,
      date: date,
      clock_in: Time.zone.local(date.year, date.month, date.day, 8, 0),
      clock_out: Time.zone.local(date.year, date.month, date.day, 17, 0)
    )
  end

  test "a second record for the same employee and day is rejected" do
    assert record_for.save

    dupe = record_for
    assert_not dupe.save
    assert_includes dupe.errors.full_messages.join, "already has a time record for this employee"
  end

  test "the database refuses a duplicate even when validation is skipped" do
    record_for.save!

    assert_raises(ActiveRecord::RecordNotUnique) do
      record_for.save!(validate: false)
    end
  end

  test "the same day for a different employee is fine" do
    other = Employee.create!(name: "Other", person_id: "TDTR002", basic_rate: 500)
    assert record_for.save
    assert record_for(employee: other).save
  end

  test "a different day for the same employee is fine" do
    assert record_for.save
    assert record_for(@date + 1.day).save
  end

  test "updating an existing record does not trip its own uniqueness check" do
    record = record_for
    record.save!

    record.clock_out = Time.zone.local(@date.year, @date.month, @date.day, 19, 0)
    assert record.save, record.errors.full_messages.join(", ")
  end

  test "a record without a date is rejected" do
    record = record_for
    record.date = nil

    assert_not record.save
    assert_includes record.errors[:date], "can't be blank"
  end
end
