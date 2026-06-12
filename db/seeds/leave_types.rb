# Seeds standard Philippine leave types. Idempotent — keyed by code.
#
# Credits reflect common private-sector practice; SIL (Service Incentive Leave)
# is the statutory 5-day minimum under the Labor Code. Adjust per company policy.

LEAVE_TYPES = [
  { code: "VL",  name: "Vacation Leave",          paid: true,  requires_approval: true,  default_annual_credits: 0,  color: "primary", description: "Planned time off." },
  { code: "SL",  name: "Sick Leave",              paid: true,  requires_approval: true,  default_annual_credits: 0,  color: "warning", description: "Illness or medical reasons." },
  { code: "SIL", name: "Service Incentive Leave", paid: true,  requires_approval: true,  default_annual_credits: 5,  color: "success", description: "Statutory 5-day leave (Labor Code)." },
  { code: "ML",  name: "Maternity Leave",         paid: true,  requires_approval: true,  default_annual_credits: 0,  color: "info",    description: "105 days under RA 11210." },
  { code: "PL",  name: "Paternity Leave",         paid: true,  requires_approval: true,  default_annual_credits: 7,  color: "info",    description: "7 days for married male employees." },
  { code: "BL",  name: "Bereavement Leave",       paid: true,  requires_approval: true,  default_annual_credits: 0,  color: "dark",    description: "Death of an immediate family member." },
  { code: "EL",  name: "Emergency Leave",         paid: false, requires_approval: true,  default_annual_credits: 0,  color: "danger",  description: "Unforeseen urgent matters." },
  { code: "LWOP", name: "Leave Without Pay",      paid: false, requires_approval: true,  default_annual_credits: 0,  color: "secondary", description: "Unpaid leave." }
].freeze

LEAVE_TYPES.each do |attrs|
  lt = LeaveType.find_or_initialize_by(code: attrs[:code])
  lt.assign_attributes(attrs)
  lt.save!
end

puts "Seeded #{LEAVE_TYPES.size} leave types."
