# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

**Development (local, non-Docker):**
```bash
bin/dev                        # Start Rails + Dart Sass watcher (via Procfile.dev)
bin/rails server               # Rails only
bin/rails dartsass:watch       # CSS watcher only
```

**Database:**
```bash
bin/rails db:prepare           # Create, migrate, and seed
bin/rails db:migrate
bin/rails db:seed
```

**Tests:**
```bash
bin/rails test                             # All tests
bin/rails test test/models/payroll_test.rb # Single file
bin/rails test test/models/payroll_test.rb:42  # Single test by line
```

**Linting:**
```bash
bundle exec rubocop             # Check style (inherits rubocop-rails-omakase)
bundle exec rubocop -a          # Auto-fix safe offenses
```

**Docker (client/production deployment):**
```bash
docker compose up -d
docker compose exec web rails db:prepare   # First-time only
docker compose pull web && docker compose up -d  # Upgrade
```

Ruby version: **3.2.2** (see `.ruby-version`). Rails 8.1, PostgreSQL 16.

## Architecture

### Core Payroll Pipeline

The payroll calculation follows a strict pipeline:

1. **DTR Import** — `DailyTimeRecordImporter` ingests attendance from an Excel/CSV file or Google Sheets (via service account at `config/google_service_account.json`). Each row is matched to an `Employee` by `person_id`. The expected column order is: `person_id, fname, lname, date (MM/DD/YYYY), clock_in, clock_out`.

2. **Time Slicing** — Saving a `DailyTimeRecord` triggers `TimeSlicerService` via `before_save`. The service splits a clock-in/clock-out span into typed segments (regular, overtime, night differential, holiday, rest day) by inserting boundary points at shift start/end, break start/end, 22:00, 06:00, and midnight. Each segment becomes a `TimeSlice` record with a `multiplier_code` (e.g. `RH`, `SNWH-RD-OT`, `OD-OT`) looked up from `PayMultiplier`.

3. **Payroll Generation** — `PayrollGenerator` (called from `PayrollsController#generate`) iterates over employees, reads their `TimeSlice` records for the period, applies each slice's `multiplier_percent` to compute `basic_pay / overtime_pay / holiday_pay / rest_day_pay / night_diff_pay`, and creates a `Payroll` record in `status: 'draft'`.

4. **Deduction Application** — every deduction is a `PayrollDeduction` **line item** carrying a `category` enum (see `DeductionCategories::CATEGORIES`: `statutory`, `government_loan`, `cash_advance`, `goods`, `adjustment`, `standard`, `reimbursement`). `Payroll#apply_all_deductions` applies, in order: recurring `EmployeeDeduction`s, statutory (SSS/PHIC/HDMF computed by `PayrollCalculator` against `GovDeductionBracket` tables, tagged `statutory`), one-off `PendingDeduction`s, and installment cash advances. `Payroll#apply_amount_fields` (the edit path) rebuilds the column-backed categories from the form's amount fields.
   - **Reimbursements** are the one exception to "deductions subtract": they are `PayrollDeduction`s with `category: reimbursement` (`PendingDeduction#kind == reimbursement`) that **add** to pay. `calculate_final_amounts!` computes `net = max(gross − deductions, 0) + reimbursements` — added after the zero-floor (always paid) and never part of gross, so statutory bases are unaffected.

5. **Excel/PDF Output** — `ExcelPayrollGenerator` and `ExcelSummaryGenerator` produce `.xlsx` payslips using a company-specific template from `lib/templates/`. PDF payslips use Grover (headless Chrome) to render the `payrolls/show` view with layout `pdf`.

### Key Models and Relationships

```
Shift (template)
  └── Employee (belongs_to :shift, optional)
        ├── DailyTimeRecord
        │     └── TimeSlice (typed segment with multiplier_code, minutes, pay flags)
        ├── Payroll
        │     └── PayrollDeduction (snapshot of each deduction at generation time)
        └── EmployeeDeduction → Deduction (permanent defaults)

PayMultiplier  — codes like REGULAR, OD-OT, RH, SNWH-RD-OT; drives multiplier_percent
GovDeductionBracket — SSS/PhilHealth/Pag-IBIG salary bracket tables (enum: sss/philhealth/pagibig)
Holiday — date + holiday_type ("regular" | "special non-working")
```

### Shift Resolution (Two-Level)

`Employee` has its own `shift_start/shift_end/break_start/break_end` columns **and** an optional `belongs_to :shift` (the `Shift` template). The helpers `effective_shift_start`, `shift_start_time`, `break_start_time`, etc. check the template first and fall back to the employee's own columns. `TimeSlicerService` always goes through these helpers, so individual overrides work correctly.

### SSS Base Salary Logic

SSS contributions use **last month's actual gross** (pulled from the `Payroll` table) as the contribution base, **summed across every payroll that started in that month**. Pay periods here are arbitrary and often short (3–5 days), so a month routinely holds several payrolls; using any single one would be a fraction of the monthly salary and would place the employee in a far lower bracket. Payrolls are attributed to a month by `start_date`, so a period crossing a month boundary counts wholly toward the month it began in. If no prior payroll exists (new hire), it falls back to `basic_rate * 26`. This is handled in `PayrollCalculator#lookup_past_payroll_gross`.

Note the deliberate asymmetry: the **base** is monthly, but the **contribution itself is charged per payroll run** — there is no proration or once-a-month guard. That is intentional: HR controls when to withhold via the per-employee `apply_sss` / `apply_phic` / `apply_hdmf` toggles (editable inline from the Deductions Worksheet), so leaving them on across several runs in a month will withhold several times.

### Important Invariants

- **Time zone**: All time parsing is done in `Asia/Manila`. `TimeSlicerService#normalize_time` pins shift times to the DTR date in `Time.zone` to avoid "Year 2000" drift from `time` columns.
- **One DTR per employee per day**: enforced by a unique index on `daily_time_records (employee_id, date)` plus a matching model validation (`date` is also `NOT NULL`). A duplicate row double-counts its time slices, so the day is paid twice and `days_worked` inflates. The importer's `find_or_initialize_by` already updated in place; the index closes the manual-entry and concurrent-import paths, and `DailyTimeRecordImporter#import_row` rescues `RecordNotUnique` by adopting the row that won. The migration **refuses to run** on data that already violates the rule (it lists the offending pairs) rather than merging or deleting rows — attendance is payroll evidence, so which of two conflicting rows is correct is a human call.
- **Overnight shifts**: Both the importer and `DailyTimeRecord#fix_overnight_clock_out` add `1.day` to `clock_out` when it is ≤ `clock_in`.
- **Overtime grace**: 30 minutes past shift end required before overtime is counted (`OVERTIME_GRACE_MINUTES = 30`).
- **Late grace forgives PAY, not just the line item** (`LATE_GRACE_MINUTES = 5`): pay is minute-based, so a late clock-in has already shrunk `basic_pay`. Reporting `late_minutes = 0` inside the grace would only suppress the restore *and* the deduction — which cancel — leaving the employee silently docked with nothing on the payslip. So `calculate_late` records the **true** lateness and `forgiven_late_minutes` (stored as `late_forgiven_minutes` on the DTR) marks the waived share. `PayrollGenerator` restores **all** lost minutes into `basic_pay` but deducts only `lost − forgiven`, so a within-grace arrival is paid the full day. Past the threshold nothing is waived — the 6th late minute costs all 6. **Undertime has no grace**: every minute short of shift end counts.
- **Re-generation**: `PayrollGenerator` deletes existing `draft` payrolls for the same employee+period before recreating, making it safe to re-run.
- **Cash-advance refund on destroy**: deleting a payroll refunds each collected installment back to its `CashAdvance` balance and re-opens any that were `paid_off` (`Payroll#refund_cash_advance_installments`, a `prepend: true` before_destroy that runs before the `cash_advance_payments` are cleared). This keeps balances correct and makes re-generation a wash (refund on delete → re-collect on recreate); it also avoids the FK violation from the ledger rows.
- **Cash-advance collection guards** (`apply_cash_advances`): skip if `paused`; if `skip_next`, consume it and record `skipped_until = end_date` (so re-generating that period also skips while later periods resume); otherwise skip while `end_date <= skipped_until`. The installment is **capped at available pay** (`min(next_installment, max(gross − deductions_applied_so_far, 0))`) so it never over-collects — cash advances run last (after recurring/statutory/pending) and take only what remains; reimbursements don't fund repayment. Installments post as `category: :cash_advance` with the exact label `"Cash Advance"` so they group under Company Specifics → Cash Advance and survive an edit-save (`apply_amount_fields` rebuilds that category from the Cash Advance field).
- **Reimbursements**: `category: reimbursement` line items are additions, not deductions. `total_deductions` and `deduction_line_items` exclude them; `net_pay` adds them after the floor. Only two spots sum "all" line items (`calculate_final_amounts!`, `deduction_line_items`) — both guard against reimbursements.
- **Late/undertime = whole-salary + explicit deduction (net-neutral)**: pay is minute-based, so a late clock-in *or* an early clock-out logs fewer paid minutes and `basic_pay` is already reduced. `PayrollGenerator` **adds that value back** into `basic_pay` (`(late_minutes + undertime_minutes) × rate/8/60`) so gross shows the full scheduled day, then `Payroll#apply_late_ut_deduction` posts a single matching `"Late / UT"` line (`category: :adjustment`) so net is identical to a pure minute-based net. The line survives an edit-save because `"Late / UT"` is column-backed (`COLUMN_MAP` → `late_ut_amount` field on the form, permitted in `amount_field_params`), exactly like Cash Advance. Statutory bases (PHIC/HDMF use `rate×26`; SSS uses last month's gross) sit on the whole salary. `Payroll#late_minutes_total` / `undertime_minutes_total` / `tardy_minutes_total` / `late_pay_equivalent` back the payslip's attendance summary.
- **Late/undertime minutes = paid minutes lost**: because the count drives a peso add-back *and* an equal deduction, `TimeSlicerService#calculate_late` and `#calculate_undertime` must equal the paid minutes actually forfeited. So both **exclude any overlap with the unpaid break** (`paid_minutes_between`), and both return **0 on rest days and holidays** (`scheduled_work_day?`) — there is no scheduled salary to restore on a premium day, and inflating gross there would inflate the SSS base for hours never owed. Premium work is simply paid for hours worked. Both are also **clamped to the shift window** (`min(clock_in, shift_end)` / `max(clock_out, shift_start)`), so a punch outside the shift entirely can never report more forfeited minutes than the day contains. (Restoring at the *day's* multiplier instead is a roadmap item — see ROADMAP.md §8.)
- **Inverted slice window**: `generate_slices` clips clock-in to `shift_start`, which can push it *past* clock-out when a punch both started and ended before the shift. The boundary array is sorted, so the inverted pair would come back as a positive-duration slice and pay for time never worked — hence the `return [] if c_out <= c_in` guard. The holiday cache range likewise starts at `min(@date, c_in.to_date)`, since `holiday_on_date?` reads it and a clock-in dated after the DTR would otherwise leave `@date` out.
- **Employees are archived, never deleted**: `EmployeesController#destroy` sets `active: false` instead of destroying — a hard delete cascades through `dependent: :destroy` and would take the employee's payrolls, DTRs, and cash-advance ledger with it. `Employee.active` / `.archived` scopes (archived matches `false` **or** `NULL`, for rows predating the column default); `#restore` (PATCH member route) reactivates. The index defaults to active-only via `params[:status]` (`active` | `archived` | `all`, whitelisted). Payroll generation and the deductions worksheet already filtered on `active: true`; the manual payroll and DTR forms now offer active employees only, plus the currently-assigned one when editing.
- **Payroll index filters persist**: `PayrollsController::REMEMBERED_FILTERS` (`start_date`, `end_date`, `companies`, `payment_method`) are mirrored into `session[:payroll_filters]` by the `restore_saved_filters` before_action. A request carrying **any** filter key wins and replaces the saved set; a request with **none** (the navbar link, the redirects after generate/delete) restores it. That asymmetry is what lets the filter chips and "Clear all" remove a filter — they always carry the dates, so the removal is saved rather than undone. `payroll_ids` (bulk-select) is excluded on purpose: it is a transient selection, not a filter.
- **Payment method**: admin-managed `PaymentMethod` records (Settings → Payment Methods). `Employee.payment_method` is a **string** storing the method's stable `key`; `Employee#payment_method_meta` resolves label/icon/color from the record (with a fallback if removed). The `key` is derived once from the label at creation and never changes on rename, so employee references stay valid. A method in use by any employee cannot be deleted (controller guard).
- **Excel payslip layout**: each slip block in `lib/templates/*.xlsx` is `SLIP_HEIGHT = 27` rows (REIMBURSEMENT row sits after NIGHT DIFF PAY, at `r+11`). All company templates must share this layout or `ExcelPayrollGenerator` output misaligns.
