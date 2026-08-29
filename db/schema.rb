# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_08_29_052817) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "cash_advance_payments", force: :cascade do |t|
    t.decimal "amount", precision: 12, scale: 2, null: false
    t.bigint "cash_advance_id", null: false
    t.datetime "created_at", null: false
    t.bigint "payroll_id", null: false
    t.datetime "updated_at", null: false
    t.index ["cash_advance_id", "payroll_id"], name: "index_cash_advance_payments_on_cash_advance_id_and_payroll_id", unique: true
    t.index ["cash_advance_id"], name: "index_cash_advance_payments_on_cash_advance_id"
    t.index ["payroll_id"], name: "index_cash_advance_payments_on_payroll_id"
  end

  create_table "cash_advances", force: :cascade do |t|
    t.decimal "balance", precision: 12, scale: 2, null: false
    t.datetime "created_at", null: false
    t.string "description"
    t.bigint "employee_id", null: false
    t.decimal "installment_amount", precision: 12, scale: 2, null: false
    t.text "notes"
    t.boolean "paused", default: false, null: false
    t.decimal "principal", precision: 12, scale: 2, null: false
    t.boolean "skip_next", default: false, null: false
    t.date "skipped_until"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["employee_id", "status"], name: "index_cash_advances_on_employee_id_and_status"
    t.index ["employee_id"], name: "index_cash_advances_on_employee_id"
  end

  create_table "companies", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "bank_name"
    t.string "brand_color"
    t.datetime "created_at", null: false
    t.string "hr_contact"
    t.string "name", null: false
    t.text "notes"
    t.string "payroll_cutoff"
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_companies_on_name", unique: true
  end

  create_table "daily_time_records", force: :cascade do |t|
    t.string "abnormal_situation"
    t.time "break_end"
    t.time "break_start"
    t.datetime "clock_in"
    t.datetime "clock_out"
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.bigint "employee_id", null: false
    t.integer "holiday_minutes"
    t.integer "late_forgiven_minutes"
    t.integer "late_minutes"
    t.integer "night_diff_minutes"
    t.decimal "override_amount", precision: 12, scale: 2
    t.datetime "override_cleared_at"
    t.integer "override_night_diff_minutes"
    t.integer "override_overtime_minutes"
    t.string "override_reason"
    t.integer "override_regular_minutes"
    t.integer "overtime_minutes"
    t.time "shift_end"
    t.time "shift_start"
    t.text "shift_work_days", array: true
    t.integer "undertime_minutes"
    t.datetime "updated_at", null: false
    t.index ["employee_id", "date"], name: "index_daily_time_records_on_employee_id_and_date", unique: true
    t.index ["employee_id"], name: "index_daily_time_records_on_employee_id"
  end

  create_table "deductions", force: :cascade do |t|
    t.boolean "active"
    t.decimal "amount", precision: 12, scale: 2
    t.integer "amount_type"
    t.string "applies_to"
    t.string "category"
    t.integer "category_kind", default: 5, null: false
    t.datetime "created_at", null: false
    t.string "deduction_type"
    t.integer "employee_group_id"
    t.string "name"
    t.text "notes"
    t.integer "statutory_kind", default: 0, null: false
    t.datetime "updated_at", null: false
  end

  create_table "employee_deductions", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.decimal "amount", precision: 12, scale: 2
    t.datetime "created_at", null: false
    t.bigint "deduction_id", null: false
    t.bigint "employee_id", null: false
    t.datetime "updated_at", null: false
    t.index ["deduction_id"], name: "index_employee_deductions_on_deduction_id"
    t.index ["employee_id", "deduction_id"], name: "index_employee_deductions_on_employee_and_deduction", unique: true
    t.index ["employee_id"], name: "index_employee_deductions_on_employee_id"
  end

  create_table "employees", force: :cascade do |t|
    t.boolean "active", default: true
    t.decimal "allowance_per_day"
    t.boolean "apply_hdmf", default: false, null: false
    t.boolean "apply_phic", default: false, null: false
    t.boolean "apply_sss", default: false, null: false
    t.decimal "basic_rate"
    t.time "break_end"
    t.time "break_start"
    t.string "company"
    t.datetime "created_at", null: false
    t.string "name"
    t.string "pagibig_number"
    t.string "payment_method", default: "cash", null: false
    t.string "person_id"
    t.string "philhealth_number"
    t.text "rest_days", default: ["Saturday", "Sunday"], array: true
    t.string "schedule"
    t.time "shift_end"
    t.bigint "shift_id"
    t.time "shift_start"
    t.string "sss_number"
    t.string "status_of_employment"
    t.string "tin"
    t.datetime "updated_at", null: false
    t.text "work_days", default: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"], array: true
    t.index ["person_id"], name: "index_employees_on_person_id", unique: true
    t.index ["shift_id"], name: "index_employees_on_shift_id"
  end

  create_table "gov_deduction_brackets", force: :cascade do |t|
    t.decimal "amount", precision: 12, scale: 2, null: false
    t.datetime "created_at", null: false
    t.integer "deduction_type", null: false
    t.decimal "range_max", precision: 12, scale: 2, null: false
    t.decimal "range_min", precision: 12, scale: 2, null: false
    t.datetime "updated_at", null: false
  end

  create_table "holidays", force: :cascade do |t|
    t.string "applies_to"
    t.datetime "created_at", null: false
    t.date "date"
    t.string "holiday_type"
    t.string "name"
    t.text "notes"
    t.datetime "updated_at", null: false
  end

  create_table "leave_types", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "code", null: false
    t.string "color", default: "secondary", null: false
    t.datetime "created_at", null: false
    t.decimal "default_annual_credits", precision: 5, scale: 2, default: "0.0", null: false
    t.text "description"
    t.string "name", null: false
    t.boolean "paid", default: true, null: false
    t.boolean "requires_approval", default: true, null: false
    t.datetime "updated_at", null: false
    t.index "lower((code)::text)", name: "index_leave_types_on_lower_code", unique: true
  end

  create_table "pay_multipliers", force: :cascade do |t|
    t.decimal "base_multiplier"
    t.string "code"
    t.datetime "created_at", null: false
    t.string "holiday_type"
    t.string "name"
    t.boolean "overtime"
    t.boolean "rest_day"
    t.datetime "updated_at", null: false
  end

  create_table "payment_methods", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "color", default: "text-muted"
    t.datetime "created_at", null: false
    t.string "icon", default: "wallet2"
    t.string "key", null: false
    t.string "label", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_payment_methods_on_key", unique: true
  end

  create_table "payroll_deductions", force: :cascade do |t|
    t.decimal "amount", precision: 12, scale: 2
    t.integer "category"
    t.datetime "created_at", null: false
    t.bigint "deduction_id"
    t.string "label"
    t.string "note"
    t.bigint "payroll_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["deduction_id"], name: "index_payroll_deductions_on_deduction_id"
    t.index ["payroll_id", "category"], name: "index_payroll_deductions_on_payroll_id_and_category"
    t.index ["payroll_id"], name: "index_payroll_deductions_on_payroll_id"
  end

  create_table "payrolls", force: :cascade do |t|
    t.decimal "absent_holiday_pay", precision: 10, scale: 2, default: "0.0"
    t.decimal "allowance"
    t.decimal "basic_pay"
    t.datetime "created_at", null: false
    t.decimal "daily_rate"
    t.integer "days_worked"
    t.bigint "employee_id", null: false
    t.date "end_date"
    t.decimal "gross_pay", precision: 12, scale: 2
    t.decimal "holiday_pay"
    t.decimal "net_pay", precision: 12, scale: 2
    t.decimal "night_diff_pay"
    t.decimal "overtime_pay"
    t.datetime "processed_at"
    t.decimal "rest_day_pay"
    t.date "start_date"
    t.string "status"
    t.decimal "total_deductions", precision: 12, scale: 2
    t.datetime "updated_at", null: false
    t.index ["employee_id"], name: "index_payrolls_on_employee_id"
  end

  create_table "pending_deductions", force: :cascade do |t|
    t.decimal "amount", precision: 12, scale: 2, null: false
    t.datetime "created_at", null: false
    t.string "description", null: false
    t.bigint "employee_id", null: false
    t.integer "kind", default: 0, null: false
    t.text "notes"
    t.bigint "payroll_id"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["employee_id", "status"], name: "index_pending_deductions_on_employee_id_and_status"
    t.index ["employee_id"], name: "index_pending_deductions_on_employee_id"
    t.index ["payroll_id"], name: "index_pending_deductions_on_payroll_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "shifts", force: :cascade do |t|
    t.time "break_end"
    t.time "break_start"
    t.datetime "created_at", null: false
    t.string "name"
    t.time "shift_end"
    t.time "shift_start"
    t.datetime "updated_at", null: false
  end

  create_table "time_slices", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "daily_time_record_id", null: false
    t.datetime "end_time"
    t.boolean "holiday"
    t.integer "late", default: 0, null: false
    t.integer "minutes"
    t.string "multiplier_code"
    t.string "multiplier_name"
    t.decimal "multiplier_percent", precision: 5, scale: 2
    t.boolean "night_diff"
    t.boolean "overtime", default: false, null: false
    t.decimal "pay", precision: 12, scale: 2
    t.boolean "rest_day"
    t.datetime "start_time"
    t.datetime "updated_at", null: false
    t.index ["daily_time_record_id"], name: "index_time_slices_on_daily_time_record_id"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.string "name"
    t.string "password_digest", null: false
    t.integer "role", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  create_table "versions", force: :cascade do |t|
    t.datetime "created_at"
    t.string "event", null: false
    t.bigint "item_id", null: false
    t.string "item_type", null: false
    t.text "object"
    t.text "object_changes"
    t.string "whodunnit"
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
  end

  add_foreign_key "cash_advance_payments", "cash_advances"
  add_foreign_key "cash_advance_payments", "payrolls"
  add_foreign_key "cash_advances", "employees"
  add_foreign_key "daily_time_records", "employees"
  add_foreign_key "employee_deductions", "deductions"
  add_foreign_key "employee_deductions", "employees"
  add_foreign_key "employees", "shifts"
  add_foreign_key "payroll_deductions", "deductions"
  add_foreign_key "payroll_deductions", "payrolls"
  add_foreign_key "payrolls", "employees"
  add_foreign_key "pending_deductions", "employees"
  add_foreign_key "pending_deductions", "payrolls"
  add_foreign_key "sessions", "users"
  add_foreign_key "time_slices", "daily_time_records"
end
