class FixWorkDaysDefaults < ActiveRecord::Migration[8.1]
  def up
    change_column_default :employees, :work_days,
      from: [ "Mon", "Tue", "Wed", "Thu", "Fri" ],
      to:   [ "Monday", "Tuesday", "Wednesday", "Thursday", "Friday" ]

    change_column_default :employees, :rest_days,
      from: [ "Sat", "Sun" ],
      to:   [ "Saturday", "Sunday" ]
  end

  def down
    change_column_default :employees, :work_days,
      from: [ "Monday", "Tuesday", "Wednesday", "Thursday", "Friday" ],
      to:   [ "Mon", "Tue", "Wed", "Thu", "Fri" ]

    change_column_default :employees, :rest_days,
      from: [ "Saturday", "Sunday" ],
      to:   [ "Sat", "Sun" ]
  end
end
