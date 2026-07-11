# Seeds the two built-in payment methods. Idempotent — safe to re-run.
# Additional methods are managed by admins in the app (Settings → Payment Methods).
[
  { key: "cash",         label: "Cash",         icon: "cash-stack",               color: "text-muted", position: 0 },
  { key: "landbank_atm", label: "Landbank ATM", icon: "credit-card-2-front-fill", color: "text-info",  position: 1 }
].each do |attrs|
  pm = PaymentMethod.find_or_initialize_by(key: attrs[:key])
  pm.update!(attrs)
end
puts "  Seeded #{PaymentMethod.count} payment methods."
