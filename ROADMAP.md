# Payroll SMT — Roadmap & Feature Tracker

Living document for planned changes and features. Update status as work lands.

**Status legend:** ✅ Done · 🚧 In progress · 📋 Planned · 💡 Idea / needs scoping · ❌ Won't do (for now)

---

## Current State (Baseline — 2026-06-07)

What already works:

- ✅ Core payroll pipeline: gross → auto deductions → manual deductions → net pay
- ✅ Overlapping hour types via `TimeSlice` (regular, OT, night diff, holiday, rest day, and combinations like `SNWH-RD-OT`)
- ✅ Statutory deductions (SSS, PhilHealth, Pag-IBIG) from `GovDeductionBracket` tables
- ✅ Manual deductions (cash advance, rice, groceries, materials, SSS/HDMF loans, standard `Deduction` records)
- ✅ Late/undertime deductions from attendance
- ✅ Employee CRUD + bulk update, shift assignment, active/inactive
- ✅ Timesheet import (Excel/CSV + Google Sheets)
- ✅ Payslips: Excel (caxlsx) + PDF (Grover), bulk print, summary download
- ✅ Attendance report (absences, lates, OT) filterable by company
- ✅ Multi-company support (string field on employee)
- ✅ Flexible pay cycles (arbitrary start/end dates)
- ✅ Payroll status (draft/processed), safe re-generation

Known gaps (from spec review):

- ✅ Authentication + role-based authorization (admin / HR / viewer) — added 2026-06-07
- ❌ No audit trail / version tracking
- ❌ Company is a string, not a first-class table
- ❌ No government ID number fields (SSS/PhilHealth/Pag-IBIG/TIN) on employees
- ❌ No deduction pending → resolved workflow
- ❌ No installment-based cash advances
- ❌ No attendance correction workflow
- ❌ No live biometric (NGTECO) integration
- ❌ No 13th month pay, leave, recruitment, performance modules

---

## Planned Features

> Add features here as we decide on them. Each gets a checklist so we can track sub-tasks.

### 1. Authentication & Roles
**Status:** ✅ Done · **Priority:** High

- [x] **Phase A** — Authentication (login/logout): Rails 8 built-in (User + Session, has_secure_password), all controllers locked down, seeded admin, styled login + navbar account menu
- [x] **Phase B** — Role-based access (admin / HR / viewer): `role` enum on users, `Authorization` concern enforces per-action (`require_staff`/`require_admin`), admin-only Users CRUD, navbar gating + role badge

**Permission matrix:** Admin = full + users + settings config · HR = operational (employees/attendance/payroll/deductions) + reports, read-only settings · Viewer = read-only everywhere. New users default to Viewer.

### 2. Audit Trail / Version Tracking
**Status:** ✅ Done · **Priority:** Medium

- [x] Track who/what/when via PaperTrail on Employee, Payroll, Deduction, DailyTimeRecord
- [x] Global admin-only `/audit_log` (filter by record type + event)
- [x] Per-record "Change History" panel on show pages (admin-only)
- [ ] (optional, not done) rollback support — PaperTrail supports `version.reify`; UI not built
- _Note: PayrollDeduction intentionally not audited (rebuilt wholesale on every recompute → would flood the log; the Payroll record captures the meaningful change)._

### 3. Companies as First-Class Model
**Status:** ✅ Done (pragmatic) · keyed by name, not FK

- [x] `companies` table (name, payroll_cutoff, bank_name, hr_contact, notes, active) + admin CRUD
- [x] Seeded from existing employee company names (`db/seeds/companies.rb`); employee form gains a company datalist; `Employee#company_record` lookup
- [~] **Deferred:** migrate `company` string → `company_id` FK. The `company` string keys the Excel payslip template + logo and is used in filters across the app; a hard FK migration is high-risk and earns little over the name-keyed metadata table. Revisit only if needed.

### 4. Government ID Fields on Employees
**Status:** ✅ Done

- [x] Add `sss_number`, `philhealth_number`, `pagibig_number`, `tin`
- [x] Surface on employee form + show page + payslips (SSS/TIN, when present)

### 4b. Unify Deductions into Line Items (Option A)
**Status:** ✅ Done · **Priority:** High · **Plan:** [DEDUCTIONS_MIGRATION.md](DEDUCTIONS_MIGRATION.md)

- [x] Phase 1 — Expand: add `category`/`statutory_kind`/`label`/`position`, enums
- [x] Phase 2 — Backfill historical column data into line items + reconciliation gate (`bin/rails deductions:backfill`)
- [x] Phase 3 — Switch write path (statutory by `statutory_kind`, simplify `calculate_final_amounts!`)
- [x] Phase 4 — Switch read path (views + Excel via scoped sums)
- [x] Phase 5 — Contract: drop hardcoded columns + dead helpers

### 4c. Better Employee View (payroll history)
**Status:** ✅ Done

- [x] Employee show page lists all attached payrolls (period, gross, deductions, net, status, link)
- [x] Lifetime net total + count badge

### 4d. In-App User Manual
**Status:** ✅ Done

- [x] "User Manual" nav tab renders `USER_MANUAL.md` as styled HTML (Redcarpet; tables, code, headings)

### 5. Deduction Pending → Resolved Workflow
**Status:** ✅ Done

- [x] `PendingDeduction` model (employee one-off: penalty/loan/cash advance) with status lifecycle (pending → applied → cancelled)
- [x] Pending deductions auto-apply as line items on payroll generation and are marked `applied` (idempotent on re-generation)
- [x] Managed from the employee profile (add / cancel / remove); applied ones link to their payroll

### 6. Installment-Based Cash Advances
**Status:** ✅ Done

- [x] `CashAdvance` (principal, installment_amount, balance, status) + `CashAdvancePayment` ledger
- [x] Auto-deducts one installment per payroll generation; balance decremented once (idempotent via the ledger), caps final installment at balance, marks `paid_off`
- [x] Managed from the employee profile (progress bar, cancel to stop future installments)
- _Note: deleting a payroll refunds its collected installments back to the advance's balance and re-opens paid-off advances (`Payroll#refund_cash_advance_installments`), so both manual deletion and re-generation stay correct._

### 7. 13th Month Pay
**Status:** ✅ Done

- [x] `ThirteenthMonthCalculator` — total basic pay for the calendar year ÷ 12 (PH standard; basic excludes allowances/OT/premiums/ND)
- [x] Report at `/thirteenth_month_report` (year + company filter, per-employee + totals), under a new Reports nav menu

### 8. Tardiness Restore at the Day's Multiplier
**Status:** 💡 Idea / needs scoping · **Priority:** Low

Today late/undertime minutes are counted **only on ordinary scheduled work days** — `TimeSlicerService#scheduled_work_day?` returns 0 on rest days and holidays, so premium days get no `"Late / UT"` line at all. That keeps gross truthful and the SSS base honest, at the cost of an inconsistent-looking payslip (someone late on Dec 25 shows no deduction line).

The alternative is to restore the forfeited pay **at the rate it would have been earned at**:

- [ ] Price the counterfactual full shift (run the slicer over `shift_start..shift_end`) and diff the money against the actual slices
- [ ] Split the add-back into the matching bucket — `holiday_pay` / `rest_day_pay` / `night_diff_pay`, not just `basic_pay`
- [ ] Handle the compound cases the naive version gets wrong: late at shift start vs. undertime at shift end carrying different multipliers on the same day, undertime eating into 22:00+ night-diff hours, midnight crossings into a different holiday type

_Note: **net pay is identical either way** — the add-back and the deduction cancel. This is purely about how gross is presented and, downstream, next month's SSS base (which uses last month's gross). Only worth building if the client wants a Late / UT line on every tardy day regardless of day type. The current guard is a strict subset, so nothing gets thrown away._

---

## Backlog / Ideas

- 💡 Attendance correction workflow (missed punches)
- 💡 Live NGTECO biometric integration
- 💡 Leave / vacation management
- 💡 Recruitment & performance modules
- 💡 Consolidated cross-company attendance reports

---

## Changelog

Record notable changes here as they land (newest first).

- **2026-08-29 — v6.2.0** — **Per-day attendance breakdown, manual day overrides, and single-payroll re-generation.** Suite 387 → 418, green.
  - **The payslip now shows every day in the period and what it paid** — punches, the day's resolved multiplier codes, its own hourly rate, worked/late/undertime/overtime/night minutes, and the day's pay. An odd total could not previously be traced back to the attendance behind it. `PayrollBreakdown` derives each figure exactly as `PayrollGenerator` does, and `#reconciles?` asserts the rows add up to the payroll's own earnings; when they don't — the time records changed after generation — the payslip says so instead of quietly showing two different truths.
  - **A day's pay can be overridden by hand**, edited inline from the breakdown. Minute overrides (regular / overtime / night) are priced through the normal multipliers so the money stays `minutes × rate × multiplier`; `override_amount` is a flat escape hatch that beats them. A reason is required and PaperTrail records who and when. The override lives on the **time record**, since both payrolls and time slices are rebuilt wholesale and would lose it. The day's *type* still comes from the calendar — the operator sets the amount, not the classification — and an overridden day draws no tardiness restore on top. Correcting the punches **discards** the override and flags the day, so a stale manual figure can never outlive the attendance it was based on.
  - **Re-generate a single payroll from its own page**, rather than retyping the period into the batch form and rebuilding every employee in the company. Drafts only: `PayrollGenerator` scopes its delete to draft, so re-generating anything else would leave the original in place and add a duplicate beside it.
  - **Fixed in self-review: the override controls were reaching the PDF.** `payrolls/show` is also what Grover renders, so the pencil column, the inline form's input fields and its Save/Remove buttons were landing on payslips handed to employees. All now `d-print-none`, with a test that walks every control in the breakdown and fails unless each is excluded from print.
- **2026-08-22 — v6.1.1** — **Payslips now reconcile against themselves.** Reported from a live payslip in v6.1.0.
  - **The payslip did not add up.** Only `gross_pay` and `net_pay` carry `scale: 2`; the component columns have none, so the generator stored raw float arithmetic in them (`basic_pay 6110.005`, `overtime_pay 39.16666666666666`) and rounded gross from those values while the view printed each line rounded. A live payslip showed 6,110.01 + 39.17 + 260.00 = **6,409.18 under a printed gross of 6,409.17**. The half-centavo came from the late/UT restore — 210 undertime minutes at ₱470/day is 205.625, rounded to 205.63 going into basic pay while the slices had lost the exact amount. Gross is now built from components already rounded to centavos. Net-neutrality of the Late / UT line is unaffected: restore and deduction still use the same rounded figure. **Existing payrolls keep their stored values until re-generated.** The schema is still inconsistent (unscaled component columns) — tightening it would round existing historical rows, so it was left alone deliberately. Suite 385 → 387, green.
- **2026-08-22 — v6.1.0** — **Second payroll audit**. Six defects that moved money or lost data, each with a test that fails when that fix alone is reverted. Suite 340 → 385, green.
  - **The hourly rate was hardcoded to `basic_rate / 8.0`** while nothing enforced an eight-hour shift. Four active employees rostered 06:00–18:00 with an unpaid hour work **11 paid hours**, so a full ordinary day paid them **137.5% of their daily rate** with no overtime recorded, and the payslip looked internally consistent throughout. The divisor is now each day's own scheduled paid minutes, taken from its shift snapshot, so a schedule change still never re-prices history and a period straddling one pays each day on the schedule it was worked under. Late/undertime is valued day by day for the same reason. ⚠️ **Open question** — see the A&W note below.
  - **Editing a payroll silently deleted deductions.** `apply_amount_fields` cleared every line item in the column-backed categories but rebuilt only the eleven hardcoded labels, so a recurring `"Pag Ibig Loan"` or `"Rice Allowance"` — both already in the seed catalog — vanished on the first edit-save with nothing to restore it. The delete is now scoped to labels the submitted columns actually rewrite.
  - **Editing the Cash Advance figure desynced the ledger permanently.** The edit path rewrote the line item but never moved `CashAdvance#balance` or its payment rows, so the payslip and the balance drifted apart and deleting the payroll refunded the ledger amount rather than what was withheld. `sync_cash_advance_ledger!` reconciles the difference, bounded both ways and never reviving a cancelled advance.
  - **Night differential over-counted on pre-dawn starts.** Each day emitted only the *next* day's 06:00 cut, so a clock-in in the small hours left the morning uncut and `build_slice` — which reads the slice's start hour — billed the whole span as night differential: an 04:00–13:00 shift drew 240 night minutes instead of 120.
  - **Shift boundaries were pinned through `Date#to_time`**, which builds midnight in the *system* zone. On any host east of Manila (JST/AEST/NZST) that lands on the previous day, so the whole day sliced against yesterday's schedule. Invisible on hosts west of Manila, which is why it survived.
  - **A zero-length break doubled the hourly rate** (found reviewing this branch's own work): the pay basis rolled a break end forward on `<=` where the slicer uses `<`, so a 12:00–12:00 break swallowed the afternoon and an 08:00–17:00 day measured 240 paid minutes instead of 540. Latent — no such row exists.
  - **The payslip hid premium-day overtime.** The Overtime tile was scoped to ordinary days, so an employee who had just worked two hours of rest-day overtime was shown "0h 00m". It now reports all overtime and matches the time record, noting that the premium is paid inside the Holiday/RD figure. Each tile also reports **equivalent days**, converted at that record's own basis so a full shift reads as 1 day on any roster.
  - **Accepted, not changed** (reviewed with the owner): the 30-minute overtime grace discarding those minutes outright; a complete record with no paid minutes still drawing the daily allowance; and an incomplete record on a regular holiday still drawing absent-holiday pay.
  - ⚠️ **Open — the A&W four.** Their 06:00–18:00 roster is matched by 88 time records clocking exactly 06:00 and 18:00, so it is not bad data. But every employee in the system is on the same ₱500 daily rate, which leaves those four on ₱45.45/hr against everyone else's ₱62.50. This release takes them from ₱687.50 to ₱500.00 a day; the Labor Code reading (divisor capped at 8 hours, overtime beyond) gives ₱734.38. **Settle before this reaches production payslips.**
- **2026-08-11 — v6.0.0** — **Payroll correctness audit**. A full audit of the pipeline turned up several defects that moved money; each fix has a test that fails when that fix alone is reverted. Suite 298 → 340, green.
  - **Rest days and holidays were priced against a shift that does not exist on those days.** `generate_slices` clipped the clock-in to `shift_start` and treated `shift_end` as the overtime line, so premium work was both under- and overpaid: a rest-day 06:00 start on an 08:00 shift lost two hours outright (₱780 for a 9-hour day instead of ₱1,040), and a 5-hour rest-day evening billed entirely at RD-OT 169% instead of RD 130% (₱845 instead of ₱650). Holidays shared it with bigger swings (₱1,200 instead of ₱1,600). Premium days now start at the actual clock-in and put the overtime line at **8 paid hours**. Ordinary days unchanged.
  - **Night differential is now additive**, by owner decision: a flat 10% of the **base** hourly rate per night hour rather than 10% of the premium-adjusted rate, so the same hour of darkness is no longer worth more on a premium day (8 rest-day night hours: ₱104 → ₱80). This **reverses** FIXES.md §2 — see the warning there.
  - **Blanking a punch left the day fully paid.** The attendance callback returned early on a missing punch, skipping the *cleanup* along with the calculation, so the previous run's slices and counters survived. Records missing a punch are now reset, flagged **Incomplete**, and **skipped by payroll entirely** — not a day worked, no allowance, not attendance evidence for the day-before holiday rule. Surfaced on the DTR index (badge + `Incomplete` filter) and in the generation flash.
  - **A clock-out equal to the clock-in** was rolled forward a day into a 24-hour span that paid ~15 hours. Now strictly less-than.
  - **Holidays could not be created or edited at all.** `normalize_holiday_type` was a `before_save`, which runs *after* validation, so the form's own "Regular" option failed the inclusion check. The casing was not cosmetic: `absent_holiday_pay` queries `holiday_type: "regular"` exactly, so the capitalized rows in the database matched nothing and **the day-before regular-holiday rule had never paid out**. Migration `NormalizeHolidayTypeCasing` fixes existing rows.
  - **Time records now snapshot their schedule** (`shift_start/end`, `break_start/end`, `shift_work_days` on `daily_time_records`). The slicer resolved it live from the employee, so editing a `Shift` template re-priced history the moment any old record was re-saved. `work_days` is included since it drives rest-day classification. Backfilled for all existing records.
  - **Payroll index paginated** at 25 rows, with the stat tiles reading a SQL aggregate over the full filtered scope (summing the page would have reported "gross on this page" under a "Gross" label) and the xlsx summary left unpaginated. Also: **Pagy 9 renamed `items:` to `limit:`**, so every call site here was silently falling back to the default 20 — the audit log asked for 50 and rendered 20.
  - **Fresh deployments could not boot.** `db:seed` raised `NoMethodError` on the dropped `landbank_atm` attribute; since compose runs `db:prepare && rails server`, the seed aborted and the server never started. Existing deployments were unaffected.
  - Also: night-diff boundaries now use `in_time_zone` instead of `Date#to_time` (which resolves in the *system* zone, landing hours off on any host without `TZ`); the DTR status filters compared against `"Absence"`, a string the model never writes (`"Absent"`), and matched nothing; `PayrollGenerator#generate!` always returned truthy, leaving its caller's error branch dead.

- **2026-08-08** — **One time record per employee per day, enforced**. Nothing prevented two `DailyTimeRecord`s for the same employee and date, and a duplicate double-counts its time slices — the day is paid twice and `days_worked` inflates. The importer's `find_or_initialize_by` avoided it on the happy path, but a manual entry alongside an imported one, or two imports racing, would both land. Added a unique index on `(employee_id, date)` (plus `NOT NULL` on `date`, which the slicer already assumed) and a matching model validation so the form shows a readable error. `DailyTimeRecordImporter#import_row` now rescues `RecordNotUnique` and adopts the row that won, so a race updates instead of aborting the import. The migration **refuses to run** on already-duplicated data, listing the offending pairs, rather than merging or deleting rows — attendance is payroll evidence. Dev DB was already clean (1,637 records, 0 duplicates, 0 null dates). Fixed a scaffold-generated controller test that had been asserting duplicates *could* be created. 7 tests; suite green (298).

- **2026-08-08** — **Fix: the SSS contribution base now sums the whole month**. `PayrollCalculator#lookup_past_payroll_gross` took only the *most recent* payroll of the previous month as the SSS base. That is right only when a month is exactly one payroll — but periods here are arbitrary and often short (every 3–5 days), so the base was a few days' gross instead of a month's, dropping employees into a far lower SSS bracket than they belong in (in a worked example, ₱4,000 of an ₱8,000 month → ₱250 instead of ₱900). It now sums `gross_pay` across every payroll that *started* in the month, so a period crossing a month boundary counts wholly toward the month it began in, and the new-hire fallback to `basic_rate × 26` is unchanged. Behaviour is identical wherever a month holds one payroll. Note this fixes the **base** only — the contribution is still charged once per payroll run by design, with HR controlling when to withhold via the per-employee `apply_sss`/`apply_phic`/`apply_hdmf` toggles. 6 tests; suite green (291).

- **2026-07-29** — **Fix: the late grace now actually forgives pay**. It previously had **zero effect on take-home** — an employee 3 minutes late lost exactly 3 minutes of pay, same as with no grace at all. Because pay is minute-based, the late clock-in had already shrunk `basic_pay`; zeroing `late_minutes` only suppressed the add-back *and* the deduction, which cancel. The grace was therefore making the shortfall **invisible** (no Late / UT line) and breaking the whole-salary rule (gross read 477 of 480) for precisely the small latenesses it was meant to excuse. Now `calculate_late` records the true lateness and a new `late_forgiven_minutes` column marks the waived share; the generator restores every lost minute into `basic_pay` but deducts only the unforgiven ones. A 3-minute arrival is paid the **full day** with no deduction line; past the threshold nothing is waived (6 minutes late still costs 6, not 1). Payslip shows an "Nm forgiven" note. 5 tests; suite green (282).

- **2026-07-29** — **Fix: tardiness bounds and the inverted slice window** (audit of the undertime commit). Four fixes in `TimeSlicerService`. (1) **Undertime was unbounded** when clock-out preceded shift start — a 06:00–07:00 punch on an 8–17 shift logged 540 forfeited minutes against a 480-minute day. (2) **Late had the same flaw** at the other end (a 20:00 clock-in logged 660). Both are now clamped to the shift window, so neither can exceed a full scheduled day and the two can never overlap. Net pay was already safe — the add-back and deduction cancel — but gross, and therefore next month's SSS base, was inflated for hours never owed. (3) **Phantom paid slice**: clipping clock-in to `shift_start` can push it past clock-out, and the sorted boundary pair came back as a positive slice that *paid* for 07:00–08:00; guarded with `return [] if c_out <= c_in`. (4) The holiday cache range now starts at the DTR's own date, so the rest-day/holiday guard can't silently miss a holiday when the punch is dated later. 4 tests; suite green (278).

- **2026-07-29** — **"Cash Loan" renamed to "Cash Advance"**. The label was inconsistent: the line item, the model, and the category enum all said `cash_advance`, but the payroll edit form and the Excel payslip row said "Cash Loan". Both now read **Cash Advance**. Display-only — no data, column, category, or line-item label changed, so nothing needs migrating and existing payslips keep grouping exactly as before. (The 2026-07-11 entry below and `CODE_AUDIT.md` still say "Cash Loan"; they're dated records of how it was then.)
- **2026-07-29** — **Employees are archived, not deleted**. `EmployeesController#destroy` now sets `active: false` instead of destroying the record — a hard delete cascaded through `dependent: :destroy` and silently took the employee's payroll history, DTRs, and cash-advance ledger with it. Reuses the existing `active` column, so **no migration**. New `Employee.active` / `.archived` scopes (archived matches `false` or `NULL`), a `restore` member route, an Archived stat tile, a Status filter on the directory (active-only by default), an ARCHIVED row badge with an inline restore button, and an archived banner on the profile. Payroll generation and the deductions worksheet already honored `active: true`; the manual payroll + DTR employee pickers now exclude archived staff while keeping the current selection valid when editing. 5 tests; suite green (263).
- **2026-07-29** — **Undertime joins the whole-salary treatment**. Early clock-outs are now tracked (`undertime_minutes` on `daily_time_records`, `TimeSlicerService#calculate_undertime`, **no grace period** — unlike late's 5 minutes, every minute short of shift end counts) and folded into the **same** `"Late / UT"` line — the generator restores `(late + undertime) × rate/8/60` into `basic_pay` and deducts it, so net is unchanged and gross shows the whole scheduled day at both ends of the shift. Two correctness fixes to the shared minute count, which drives a real peso deduction: it now **excludes the unpaid break** (an 11:00 clock-out on an 8–17/12–13 shift is 300 lost minutes, not 360) and returns **0 on rest days and holidays** (no scheduled salary exists to restore; the old late path inflated gross — and the SSS base — for premium hours never owed). Surfaced on the payslip tile (now "Late / UT" with a late/UT split), the DTR show + index, and the attendance report. Restoring at the day's multiplier instead is §8. 12 tests; suite green (270).
- **2026-07-18** — **Per-company payslip colors**. Companies gain a **brand color** (`brand_color` on `companies`, native color picker on the company form, validated as hex, app-indigo default). The color threads through the payslip's header banner, section separators, GROSS/NET accents on all three web/PDF surfaces — on-screen (`show`), PDF (`_payslip`), and bulk print (`_mini_slip`) — via a memoized `company_brand_color` helper mirroring `company_logo_path`. Excel payslip deferred (template-based). 3 tests; suite green (252).
- **2026-07-18** — **Late as whole-salary + explicit deduction (net-neutral)**. Payslips now show the **full scheduled salary** with lateness itemized as a `"Late / UT"` deduction instead of a quietly-reduced basic pay. `PayrollGenerator` adds the late-minute value back into `basic_pay` (so gross reflects the whole day) and `Payroll#apply_late_ut_deduction` posts a matching `:adjustment` line — take-home is **identical** to the old minute-based net. The line round-trips through the edit form's new **Late / UT** field (permitted in `amount_field_params`), like Cash Advance. Restores late clock-in only (undertime isn't tracked as minutes); statutory bases (PHIC/HDMF on `rate×26`, SSS on last month's gross) now sit on the whole salary. The payslip's late tile drops its "≈ ₱X" reference (now a real line). 4 tests; suite green (249).
- **2026-07-11** — **Cash advances: pause/skip, edit, and cash-loan categorization**. Added **Pause/Resume** (indefinite) and **Skip next** (one period, auto-resumes; re-generation-safe via a `skipped_until` date) from the employee profile, with Paused/Skips-next badges. Active advances are now **editable** (installment amount + description anytime; principal only before any collection, then locked). Installments now post as a **Cash Loan** (`category: :cash_advance`, exact "Cash Advance" label) instead of a misc/standard line, and the payroll edit Miscellaneous section shows only ad-hoc standard rows.
- **2026-07-11** — **Excel payslip: peso gross pay**. Gross pay is written as a formatted peso string (`₱1,000.00`) instead of a raw number.
- **2026-07-11** — **Admin-managed payment methods**. Payment methods are now database records administered in-app (Settings → Payment Methods, admin-only writes) instead of a code constant. New `PaymentMethod` model (label, stable `key`, icon, color, active, position); `employees.payment_method` stores the key. Add form takes a name + optional icon/color; deleting a method in use is blocked with a message. Cash + Landbank ATM seeded. 9 tests; suite green (228).
- **2026-07-11** — **Fix: deleting a payroll with cash-advance installments**. Previously raised a foreign-key violation (the `cash_advance_payments` ledger still referenced the payroll). `Payroll` now refunds each collected installment back to its advance's balance and re-opens paid-off advances on destroy, then clears the ledger — correct for both manual delete and re-generation.
- **2026-07-11** — **Extensible payment methods**. Replaced the `employees.landbank_atm` boolean with a `payment_method` enum driven by a single source-of-truth constant (`Employee::PAYMENT_METHODS`, currently Cash + Landbank ATM). Adding a method is a one-line change that flows to the employee form, the payroll filter + bulk-print/summary batching, and the per-row icon. Migration backfills existing data and is reversible. Suite green (217 runs).
- **2026-07-11** — **Reimbursements (additions to pay)**. One-off items that *add* to net instead of subtracting. New `kind` enum on `PendingDeduction` (deduction/reimbursement) and a `reimbursement` line-item category. Added at net **after** the zero-floor (always paid) and excluded from gross so SSS/statutory bases stay correct. Entered via a "+ Reimbursement…" option in the deductions-worksheet one-off dropdown **and** a Reimbursements section on the payroll edit form (rebuilt idempotently via `apply_reimbursements`). Shown on the HTML/PDF payslip, bulk print, and the Excel slip (new REIMBURSEMENT row after Night Diff; slip height 26→27; all 10 templates updated).
- **2026-07-11** — **Worksheet company-specifics + display-only late summary**. The deductions-worksheet one-off dropdown now offers the fixed Company Specifics items (Cash Advance, Rice, Materials, Groceries, Overpayment) from `COLUMN_MAP`. The payslip gained a display-only **Late** summary (total late minutes + peso equivalent at `rate/8/60`) — reference only, never a second deduction since pay is minute-based.
- **2026-06-07** — **Attendance report → monthly calendar**. Replaced the multi-employee summary table with a per-employee **monthly calendar**: each day is color-coded Present / Absent / Holiday / Rest day / Future, showing clock in–out, late minutes, and OT; today is outlined. Filters: company, employee, month (Prev/Next nav). Monthly stat tiles (present, absent, late count, late minutes, work hrs, OT hrs) + legend, and a link to detailed logs. Calendar styles in `custom.css`. 2 new tests; suite 161 runs, 0 failures.
- **2026-06-07** — **Payroll summary export split per company**. The downloaded payroll summary `.xlsx` now has **one worksheet per company** (named after the company) instead of a single combined sheet. Implemented by deep-cloning the styled template sheet once per company (Marshal round-trip within the same workbook to keep style indexes valid), each with its own header, employee rows, TOTAL row, and hidden-empty columns. Dropped the template's leftover helper sheets (Sheet2, EMPLOYEE IDS) for a clean output. Excel name rules handled (≤31 chars, sanitized, unique). 4 service tests; suite 158 runs, 0 failures.
- **2026-06-07** — **Dashboard filters**. Replaced the year picker with a filter bar: **company**, **date range** (From/To), **status** (draft/processed), plus quick-range presets (This/Last month, This/Last year, All time). Every widget (KPIs, company breakdown, deductions breakdown, recent payrolls, action items) respects the filters; pending/advances honor the company filter. Robust handling — swapped dates auto-correct, invalid dates fall back, unknown company ignored. Active-filter summary line. 3 new tests; suite 154 runs, 0 failures.
- **2026-06-07** — **Dashboard deductions breakdown**. Added a "Deductions Breakdown" widget grouping `PayrollDeduction` line items by category (statutory / government loans / cash advances / goods / adjustments / other) for the selected year, with per-category bars, %, amounts, and a total. Reconciles exactly with `Payroll.total_deductions`. Test added; suite 152 runs, 0 failures.
- **2026-06-07** — **Dashboard landing page**. New `DashboardController#index` is now the root. KPI tiles (active staff, companies, payslips & net for the year, pending deductions, outstanding advances); a **per-company breakdown** table (employees/payslips/gross/deductions/net for a selectable year, with totals); recent payrolls; upcoming holidays; action items (pending deductions + active cash advances); and an admin-only recent-activity feed from the audit log. Quick-action buttons are role-gated. Added "Dashboard" nav item. 5 tests; suite 151 runs, 0 failures.
- **2026-06-07** — **UI/UX consistency pass**. Added an app-wide design-system stylesheet (`app/assets/stylesheets/custom.css`, loaded after CDN Bootstrap) — refined indigo theme, sticky gradient navbar with active-link highlighting, consistent cards/tables/buttons/forms/alerts, footer. New view helpers (`page_header`, `stat_tile`, `empty_state`, `pill`) in ApplicationHelper. Converted index/show pages to the shared header pattern; rebuilt previously-bare pages (holidays index/show, gov-bracket show, deduction show) into cards; added KPI stat tiles to the Employees and Payroll index pages. All 15 main pages render 200; suite 146 runs, 0 failures.
- **2026-06-07** — **In-app User Manual**. New "User Manual" nav tab renders the existing `USER_MANUAL.md` as styled HTML via Redcarpet (tables, code blocks, heading anchors). Available to all signed-in users. Test added; suite 146 runs, 0 failures.
- **2026-06-07** — **13th month pay**. `ThirteenthMonthCalculator` computes total basic pay for the calendar year ÷ 12 (PH standard; basic excludes allowances/OT/premiums/ND). New report at `/thirteenth_month_report` with year + company filters, per-employee rows and totals. Nav reorganized: Attendance Report + 13th Month Pay now live under a **Reports** menu. 4 tests; suite 144 runs, 0 failures.
- **2026-06-07** — **Installment-based cash advances**. New `CashAdvance` (principal, installment_amount, balance, status) + `CashAdvancePayment` ledger. During payroll generation, one installment per active advance is deducted as a line item, the balance decremented once (idempotent — re-generation reuses the ledgered payment), the final installment caps at the remaining balance, and the advance is marked `paid_off` at zero. Managed from the employee profile with a progress bar; cancel stops future installments. Audited. 8 tests; suite 140 runs, 0 failures.
- **2026-06-07** — **Deduction pending → resolved workflow**. New `PendingDeduction` model (per-employee one-off: penalty/loan/cash advance) with status pending → applied → cancelled. Auto-applies as a payroll line item during generation and is marked `applied` (idempotent across re-generation; cancelled ones skipped). Managed from the employee profile (add/cancel/remove; applied ones link to their payroll). Audited via PaperTrail. 8 tests; suite 132 runs, 0 failures.
- **2026-06-07** — **Companies as first-class (pragmatic)**. New `companies` table (payroll_cutoff, bank_name, hr_contact, notes, active) with admin-only CRUD + audit trail, linked by name. Seeded from existing employee company names; employee form gains a company datalist; `Employee#company_record` lookup. Deferred the `company` string → `company_id` FK migration (the string keys the Excel payslip template + logo and is used in filters app-wide — high risk, low payoff). Tests added; suite 124 runs, 0 failures.
- **2026-06-07** — **Government ID fields** on employees (`sss_number`, `philhealth_number`, `pagibig_number`, `tin`). Added to the employee form (new "Government IDs" section), the profile show page, and the payslip (SSS/TIN shown when present). Optional free-text fields. Test added; suite green.
- **2026-06-07** — **Audit trail / version tracking** done (PaperTrail). `has_paper_trail` on Employee, Payroll, Deduction, DailyTimeRecord; `whodunnit` set from `Current.user` in ApplicationController. Admin-only `/audit_log` (who/what/when + field-level diff, filterable by record type & event) and a per-record "Change History" panel on show pages. Fixed a Psych 4 `safe_load` gotcha by permitting Time/Date/etc. in `ActiveRecord.yaml_column_permitted_classes` (otherwise changesets parse as empty). PayrollDeduction deliberately excluded (rebuilt on every recompute → would flood the log). 5 new tests; suite 120 runs, 0 failures.
- **2026-06-07** — **Role-based UI button gating** (polish on Phase B). Hid write controls (New/Edit/Delete/Generate/Import/Bulk) from users who can't action them across all 16 operational + settings index/show views, using `can_manage_operations?` / `can_manage_settings?`. Read access unchanged. Server-side enforcement was already the security boundary; this removes dead-end buttons. Added UI-gating regression tests. Suite: 115 runs, 0 failures.
- **2026-06-07** — **Authentication Phase B** done — role-based access control. `role` enum on users (viewer/hr/admin, default viewer); `Authorization` concern with `require_staff` (HR+) and `require_admin` guards wired into every controller's write actions; operational controllers require HR+, settings controllers (multipliers, gov brackets, shifts, holidays) require admin. Admin-only **Users CRUD** (`/users`) with safety guards (no self-delete, can't delete/demote the last admin). Navbar gates the Users link + shows a role badge. 15 new authorization/users tests; suite 112 runs, 0 failures. **Auth feature now complete.**
- **2026-06-07** — **Authentication Phase A** done. Rails 8 built-in auth (`bin/rails generate authentication`): `User` + `Session` models with `has_secure_password` (bcrypt), `Authentication` concern locks down **all** controllers (`before_action :require_authentication`), sessions/passwords controllers opt out. Added `name` to users; seeded first admin (`db/seeds/users.rb`, ENV-overridable, default `admin@servicemasterph.com` / `changeme123`). Styled Bootstrap login page; navbar now hidden when logged out and shows an account dropdown + Sign out. Existing controller tests sign in via `sign_in_as` in setup. Suite green (97 runs, 0 failures). **Note: no roles yet — every signed-in user has full access (Phase B).**
- **2026-06-07** — Deductions unification **Phase 5 (Contract)** done — **migration COMPLETE**. Dropped the 11 hardcoded deduction columns from `payrolls`; deductions now live entirely in `payroll_deductions` line items. Statutory + manual amounts write line items directly (`apply_statutory_deductions` / `apply_amount_fields`); controller splits amount fields out of `payroll_params`; removed `sync_column_deductions!`/`rebuild_deduction_line_items!` and the obsolete `deductions:backfill` task. Adding a new deduction type now needs **no migration**. Suite green (85 runs, 0 failures).
- **2026-06-07** — Fixed 5 failing `PayrollGeneratorAbsentHolidayTest` cases: the test helper called `absent_holiday_pay` with the old 2-arg signature; updated it to pass `period_dates` + `qualifying_dates` (lookback) matching the refactored method. **Test suite now fully green (0 failures, 0 errors).**
- **2026-06-07** — Fixed Excel **payroll summary export** crash (`NoMethodError: change_border`). Root cause: rubyXL 3.4.x ships `change_contents`/`change_border` as convenience methods not loaded by `require "rubyXL"`; added `require "rubyXL/convenience_methods"`. This also restores `change_contents(nil)` template-cell clearing that was silently failing under `rescue nil`.
- **2026-06-07** — Deductions unification **Phase 4 (Switch read path)** done: payslips (`show`, `_payslip`, `_mini_slip`) now render deductions dynamically from line items; legacy column getters (`sss_amount`, `cash_advance`, …) and `total_statutory` now read line items via `deduction_amount`/`deductions_in`; Excel "Other Deductions" uses `deductions_in(:standard)`. Fixed a display double-count latent after Phase 3 (the `note == 'Statutory'` filters had become no-ops). Updated `payroll_test` total_statutory test to the new architecture. (Pre-existing unrelated: `ExcelSummaryGenerator#clear_borders_below_total` RubyXL nil-cell error.)
- **2026-06-07** — Deductions unification **Phase 3 (Switch write path)** done: `calculate_final_amounts!` now totals `payroll_deductions.sum(:amount)` (no more double-counting guard); statutory looked up by `statutory_kind` instead of `name ILIKE`; column→line-item materialization centralized in `Payroll#rebuild_deduction_line_items!` (shared `DeductionCategories::COLUMN_MAP`). Legacy columns still written in parallel for safe rollback + current reads. All 26 payrolls recompute total-neutral.
- **2026-06-07** — Deductions unification **Phase 2 (Backfill)** done: `bin/rails deductions:backfill` materialized hardcoded columns into categorized `PayrollDeduction` line items (78 statutory rows), tagged master deductions, idempotent + transactional with a reconciliation gate. All 26 payrolls reconcile.
- **2026-06-07** — Added in-app Roadmap dashboard at `/roadmap` (data source: `config/roadmap.yml`).
- **2026-06-07** — Deductions unification **Phase 1 (Expand)** done: `category`/`label`/`position` on payroll_deductions, `category_kind`/`statutory_kind` on deductions, enums via shared `DeductionCategories`. No behavior change.
- **2026-06-07** — Employee show page now lists full payroll history (period, gross, deductions, net, status) with lifetime net total.
- **2026-06-07** — Baseline established; deductions unification plan written ([DEDUCTIONS_MIGRATION.md](DEDUCTIONS_MIGRATION.md)).
