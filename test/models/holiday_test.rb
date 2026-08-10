require "test_helper"

class HolidayTest < ActiveSupport::TestCase
  # holiday_type is canonically lowercase (Holiday::TYPES). The normalize callback
  # used to be a before_save, which runs AFTER validation — so the form's own
  # options were rejected by the inclusion check and no holiday could be saved at
  # all. The casing also matters downstream: PayrollGenerator#absent_holiday_pay
  # queries for "regular" exactly, so a capitalized row silently never paid out.
  test "the form's capitalized options are accepted and normalized" do
    [ [ "Regular", "regular" ], [ "Special Non-Working", "special non-working" ] ].each do |input, expected|
      holiday = Holiday.create!(name: "Test #{input}", date: unique_date, holiday_type: input)
      assert_equal expected, holiday.holiday_type
    end
  end

  test "surrounding whitespace is trimmed" do
    holiday = Holiday.create!(name: "Padded", date: unique_date, holiday_type: "  Regular  ")
    assert_equal "regular", holiday.holiday_type
  end

  test "an unknown type is still rejected" do
    holiday = Holiday.new(name: "Bogus", date: unique_date, holiday_type: "Company Outing")
    assert_not holiday.valid?
    assert_includes holiday.errors[:holiday_type].join, "not included"
  end

  test "a normalized holiday is found by the query absent-holiday pay uses" do
    date = unique_date
    Holiday.create!(name: "Regular Holiday", date: date, holiday_type: "Regular")

    assert Holiday.where(date: date, holiday_type: "regular").exists?,
           "PayrollGenerator#absent_holiday_pay looks it up with this exact casing"
  end

  test "an existing holiday can be edited" do
    holiday = Holiday.create!(name: "Renamed", date: unique_date, holiday_type: "Regular")
    assert holiday.update(name: "Renamed Again"), holiday.errors.full_messages.join(", ")
  end

  private

  # Holidays are unique per date, and the fixtures already claim a few.
  def unique_date
    @next_date = (@next_date || Date.new(2031, 1, 1)) + 1.day
  end
end
