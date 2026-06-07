# PaperTrail stores version `object` / `object_changes` as YAML and reads them
# back with Psych's safe_load, which only permits classes listed in
# ActiveRecord.yaml_column_permitted_classes (default: [Symbol]). Without Time
# and friends, parsing a changeset that contains timestamps silently returns {},
# so the audit diff would appear empty. Permit the value types we actually store.
ActiveRecord.yaml_column_permitted_classes |= [
  Symbol,
  Time,
  Date,
  DateTime,
  BigDecimal,
  ActiveSupport::TimeWithZone,
  ActiveSupport::TimeZone
]
