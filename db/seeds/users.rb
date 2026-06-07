# Seeds the first sign-in user. Idempotent — safe to re-run.
#
# Override the defaults via environment variables:
#   ADMIN_EMAIL=you@servicemasterph.com ADMIN_PASSWORD=secret ADMIN_NAME="Your Name" bin/rails db:seed
#
# Roles are added in a later phase; for now every user has full access.

email    = ENV.fetch("ADMIN_EMAIL", "admin@servicemasterph.com")
password = ENV.fetch("ADMIN_PASSWORD", "changeme123")
name     = ENV.fetch("ADMIN_NAME", "Administrator")

user = User.find_or_initialize_by(email_address: email)

if user.new_record?
  user.name = name
  user.password = password
  user.save!
  puts "Created admin user: #{email}"
  puts "  Password: #{password}  <-- change this after first login" if password == "changeme123"
else
  puts "Admin user already exists: #{email} (left unchanged)"
end
