class AddLateForgivenMinutesToDailyTimeRecords < ActiveRecord::Migration[8.1]
  def change
    add_column :daily_time_records, :late_forgiven_minutes, :integer
  end
end
