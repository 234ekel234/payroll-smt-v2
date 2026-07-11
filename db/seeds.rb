# puts "Seeding sign-in user..."
load Rails.root.join("db/seeds/users.rb")
# puts "Seeding employees..."
load Rails.root.join("db/seeds/employees.rb")
# puts "Seeding companies (from existing employees)..."
load Rails.root.join("db/seeds/companies.rb")
# puts "Seeding payrolls..."
# load Rails.root.join("db/seeds/payrolls.rb")
# puts "Seeding holidays..."
load Rails.root.join("db/seeds/holidays.rb")
# puts "Seeding multipliers..."
load Rails.root.join("db/seeds/mult.rb")
# puts "Seeding Gov Brackets..."
load Rails.root.join("db/seeds/gov_deductions.rb")
# puts "Seeding Master Deductions..."
load Rails.root.join("db/seeds/deductions.rb")
# puts "Seeding leave types..."
load Rails.root.join("db/seeds/leave_types.rb")
puts "Seeding payment methods..."
load Rails.root.join("db/seeds/payment_methods.rb")
puts "Seeding PHARMACARE July attendance..."
load Rails.root.join("db/seeds/pharmacare_july_attendance.rb")
