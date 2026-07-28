class AddUndertimeMinutesToDailyTimeRecords < ActiveRecord::Migration[8.1]
  def change
    add_column :daily_time_records, :undertime_minutes, :integer
  end
end
