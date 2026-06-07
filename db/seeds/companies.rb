# Seed Company metadata records from the distinct company names already present
# on employees. Idempotent — only creates the ones that don't exist yet.
names = Employee.distinct.pluck(:company).compact.map(&:strip).reject(&:blank?).uniq

created = 0
names.each do |name|
  next if Company.where("LOWER(name) = ?", name.downcase).exists?

  Company.create!(name: name)
  created += 1
end

puts "Companies: #{created} created, #{Company.count} total."
