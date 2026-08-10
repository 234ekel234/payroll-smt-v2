# Code Audit & Technical Reference — payroll_smt

> **Date:** 2026-08-11 (v6.0.0 audit; supersedes 2026-07-11)
> **Scope:** Full application code (`app/`, key `config/`, `db/schema.rb`, `db/seeds/`) plus the deployment path (`Dockerfile`, `docker-compose.yml`, `bin/release`).
> **Stack:** Ruby 3.2.2 · Rails 8.1 · PostgreSQL 16 · importmap/Dart Sass · Grover (PDF) · RubyXL (Excel) · PaperTrail (audit) · Pagy 9.
> **Tests:** 340 runs / 861 assertions, green. RuboCop clean (237 files). Brakeman: 4 warnings, all triaged below.

This document (1) documents how the system is built and (2) audits it — strengths, then findings ranked by severity. It complements `CLAUDE.md`, `README.md`, `USER_MANUAL.md`, `ROADMAP.md`.

---

## 0. v6.0.0 cycle — what was fixed

Ten defects, listed in full in `ROADMAP.md`'s changelog. In brief: premium-day (rest
day / holiday) pay was computed against a shift that does not exist on those days,
under- and overpaying; night differential compounded with the day's premium and is
now additive; blanking a punch left the day fully paid; a zero-length punch became a
24-hour shift; holidays could not be saved at all *and* the day-before holiday rule
had never paid out; time records now snapshot their schedule so shift edits cannot
re-price history; the payroll index is paginated; `Pagy` was silently ignoring every
`items:` option; and `db:seed` crashed, which meant a **fresh deployment could not
boot**.

Every fix carries a test that fails when that fix alone is reverted (verified by
reverting each in turn).

### Findings from the previous cycle, now closed

- **L1** (`late_ut_amount` not permitted) — fixed; permitted in `amount_field_params`.
- **M2** (cash-advance over-collection) — fixed 2026-07-11.
- **"No DB-level uniqueness on `(employee_id, date)`"** — fixed 2026-08-08.
- **"Night differential is hardcoded"** — still hardcoded, but now deliberately so
  (`PayrollGenerator::NIGHT_DIFF_RATE`); the orphaned `ND` `PayMultiplier` record is
  still unwired (see 3.3).

---

## 0b. Deployment readiness (v6.0.0)

Verified before release: fresh-database path (`db:drop/create/schema:load/seed`) exits
0; both new migrations reverse and re-apply cleanly; `assets:precompile` succeeds under
the exact command the Dockerfile uses (`SECRET_KEY_BASE_DUMMY=1`, production env);
`master.key` is excluded by `.dockerignore` and untracked by git.

Open deployment concerns, in severity order:

1. **PDF payslips cannot work in the published image.** The Dockerfile installs no
   Node and no Chromium, and `.dockerignore` excludes `/node_modules/`, yet `puppeteer`
   is a `package.json` dependency and `config/initializers/grover.rb` sets no
   `browser_ws_endpoint`. Both `Grover.new` call sites (single payslip, bulk print)
   would raise at runtime. Pre-existing — the same is true of v5.2.0. Either install
   Chromium in the image (~300 MB) or point Grover at a browserless container.
2. **Database password is hardcoded** (`secret123`) in the committed `docker-compose.yml`,
   twice. Move it to `.env` alongside `RAILS_MASTER_KEY`, which is already handled well.
3. **A fresh install seeds 71 real employees and PHARMACARE demo attendance.** A new
   client's first boot comes up populated with San Mariano Trading's staff list. Fine
   for demo installs; wrong for a real new tenant.
4. **`force_ssl`, `assume_ssl` and `config.hosts` are all commented out** in
   `production.rb`, and the app serves plain HTTP on port 3000. Acceptable on a trusted
   LAN, not over the internet.
5. **Ruby 3.2.2 reached EOL 2026-03-31** — `ruby:3.2.2-slim` receives no further
   security patches.

---

## 1. What changed since the last audit

- **Reimbursements** — `PayrollDeduction` gained a `reimbursement` category and `PendingDeduction` a `kind` enum. These are *additions* to pay: `calculate_final_amounts!` now computes `net = max(gross − deductions, 0) + reimbursements`, added after the zero-floor and excluded from gross (so statutory bases are unaffected). Entered via the deductions worksheet and the payroll edit form (`apply_reimbursements`, an idempotent rebuild).
- **Admin-managed payment methods** — new `PaymentMethod` table (label, stable `key`, icon, color, active, position). `Employee.payment_method` is now a plain string holding the key; the old code constant/enum is gone. Delete is guarded when in use.
- **Cash advances** — Pause/Resume + Skip-next (re-generation-safe via `skipped_until`), edit an active advance (installment/description always; principal only pre-collection), and **refund-on-destroy** (`Payroll#refund_cash_advance_installments`) which also fixed an FK violation when deleting a payroll with installment history. Installments now post as `category: :cash_advance` ("Cash Loan"), not standard/misc.
- **Display-only late summary** on the payslip (`Payroll#late_minutes_total` / `late_pay_equivalent`) — reference only, never a second deduction.
- **Excel payslip** — a REIMBURSEMENT row was added to all 10 templates (slip height 26→27); gross pay is now written as a peso **string** (`₱1,000.00`).

Data model additions: `payment_methods` table; `cash_advances.{paused, skip_next, skipped_until}`; `pending_deductions.kind`; `payroll_deductions.category` gained value `reimbursement (6)`.

---

## 2. Audit — Strengths (still true)

1. **Clean RBAC** — `Authentication` guarantees `Current.user`; `Authorization` gates writes (`require_staff`/`require_admin`); reads open to any signed-in user. New `PaymentMethodsController` follows the same admin-only-writes pattern.
2. **Audit trail** via PaperTrail on all financially-relevant models (now also `PaymentMethod`).
3. **Single source of truth for deductions** — the unified line-item model absorbed reimbursements cleanly as just another category, rather than a parallel mechanism.
4. **Idempotent, transactional generation** — re-running is safe; the cash-advance ledger + new refund-on-destroy keep balances correct across delete/regenerate.
5. **Re-generation safety designed in** — the skip-once feature explicitly handles the delete-and-recreate model (`skipped_until`) instead of a naive consumed flag.
6. **Secrets handled correctly** — `.gitignore` excludes `/config/*.key` and `/config/*.json`.
7. **Good test coverage** — new features each shipped with model + controller tests (reimbursement net math incl. the zero-floor case, skip re-gen safety, payment-method delete guard, refund-on-destroy).

---

## 3. Audit — Findings

Severity reflects financial-correctness and maintainability risk for an internal payroll tool. None are remote-exploitable security holes.

### 3.1 Medium

**M1 — Money is computed in `Float`, not `BigDecimal`.** *(unchanged; still open)*
All monetary math uses `.to_f`, rounding at the end. New code (`late_pay_equivalent = rate/8/60`, `apply_reimbursements`, reimbursement net math) follows the same pattern, so the surface area grew slightly. Float accumulation can drift sub-centavo and payslip lines may not reconcile to the stored total.
*Recommendation:* move currency math to `BigDecimal` (or integer centavos); at minimum round each line item consistently before summing.

**M2 — Cash-advance installment could over-collect when take-home is short.** ✅ *(FIXED 2026-07-11)*
`apply_cash_advances` previously recorded the **full** installment and decremented the balance regardless of take-home; with `net_pay` flooring at ₱0, the ledger could claim a repayment that was never withheld. Now the installment is **capped at available pay** (`amount = min(next_installment, max(gross − deductions_applied_so_far, 0))`), where cash advances are collected last (after recurring/statutory/pending) so they take only what remains; reimbursements don't fund repayment. If nothing is available, no payment/line item is created and the balance is untouched. Covered by two new tests (short-pay cap; zero take-home). *Note:* other deductions (e.g. a large recurring deduction) still simply floor net at 0 — only cash advances are ledger-backed and thus needed the guard.

**M3 — Statutory bases inconsistent; verify current brackets.** *(unchanged; still open)*
SSS uses last month's actual gross; PhilHealth/Pag-IBIG use projected monthly (`basic_rate × 26`). Confirm the seeded bracket tables are the current SSS/PhilHealth/HDMF schedules for the payroll year and document the chosen base per contribution.

**M4 — Duplicated statutory logic, one copy dead.** *(was M2; still open)*
`GovDeductionBracket.calculate_amount` still has **zero callers** (only `PayrollCalculator` is live). Delete it or make `PayrollCalculator` delegate, so one place maps salary→contribution.

### 3.2 Low

**L8 — The DTR params list permits derived columns.** *(new, 2026-08-11)*
`daily_time_record_params` permits `late_minutes`, `late_forgiven_minutes`,
`undertime_minutes`, `overtime_minutes`, `night_diff_minutes`, `holiday_minutes`,
`abnormal_situation` and `total_work_minutes` — all of which the attendance callback
derives. Three consequences: (a) the form's **Overtime** field looks like a pay control
but isn't — OT pay comes from `TimeSlice` records, so editing the column changes only
the display; (b) `late_minutes` / `undertime_minutes` *do* drive pay (the whole-salary
restore and the "Late / UT" line read them) and are writable via crafted params, yet any
manual value is silently overwritten the next time the clocks are edited; (c)
`total_work_minutes` **is not a column at all** — it is a method, so assigning it raises
`ActiveModel::UnknownAttributeError` and any request submitting it 500s (currently
unreachable only because the form never renders it).
*Recommendation:* permit only `employee_id`, `date`, `clock_in`, `clock_out`, and make
the Overtime field read-only. Confirm with the owner first — HR may believe they are
using that field.

**L1 — `late_ut_amount` not editable via the form.** ✅ *(FIXED)* — now permitted in
`amount_field_params` (`payrolls_controller.rb`).

**L2 — Excel gross pay is a text string, not a number.** *(unchanged; still open)*
`ExcelPayrollGenerator` writes gross pay as `"₱1,000.00"` (via `peso()`), while basic pay, deductions, and net remain numeric. Consequences: the cell can't be summed, and any template formula referencing gross breaks; it's also visually inconsistent (only gross is peso-formatted). Prefer applying an Excel currency **number format** to the cell (keep it numeric), and consider formatting all money cells consistently.

**L3 — Form-entered reimbursements/overrides are dropped on re-generation.** *(new)*
`apply_all_deductions` (the generation path) applies recurring + statutory + pending + cash advances, but **not** `apply_reimbursements` or `apply_amount_fields` (those are edit/create-path only). So a reimbursement (or manual amount-field override) typed on the payroll edit form is lost if that payroll is later re-generated from attendance. This is consistent with how manual misc rows already behave, but it's surprising and undocumented for reimbursements. Document it, or stage such items as `PendingDeduction`s (which *do* survive re-generation).

**L4 — `payment_method` has no inclusion validation.** *(new, informational-to-low)*
`Employee.payment_method` is a free string; nothing validates it against an existing `PaymentMethod` key. The delete guard and immutable `key` make orphans unlikely, and `payment_method_meta` degrades gracefully, but a typo via direct assignment or a data import could leave an unresolvable method. Consider validating inclusion in `PaymentMethod.pluck(:key)` (allowing the current value so deactivations don't break saves).

**L5 — Zero-length clock span becomes a 24-hour shift.** *(unchanged)*
`clock_out <= clock_in` always adds a day; a legitimate equal in/out becomes a 24h overnight. Treat `==` as invalid; reserve `+1.day` for strictly `<`.

**L6 — Service-account file handle not explicitly closed.** *(unchanged)*
`DailyTimeRecordImporter#import_from_google` passes `File.open(...)` without a block. Use `StringIO.new(File.read(path))` for deterministic release.

**L7 — Stale doc comment.** *(unchanged)*
`deduction_categories.rb` still references `Payroll#sync_column_deductions!`, which doesn't exist. Update the comment.

### 3.3 Behaviours awaiting an owner decision

These are policy calls, not defects — recorded so they are chosen rather than inherited.

- **Re-generating over a non-draft payroll creates a duplicate.** `PayrollGenerator` clears only `status: "draft"`, and nothing at the DB level prevents two payrolls for the same employee and period. Reproduced: statuses `["approved", "draft"]` for one period.
- **A complete-but-zero-minute day still draws a full day's allowance.** Clock in and out at 08:00 → `days_worked=1`, allowance paid, net = the allowance. Allowance is flat per day worked regardless of hours.
- **Form-entered reimbursements and amount overrides are lost on re-generation** (L3 above).
- **Deductions that exceed available pay are silently lost.** Only cash advances are ledger-backed; a ₱5,000 recurring deduction against ₱3,000 of pay just floors net at zero, with no carry-forward.
- **Any signed-in user can view every payslip, salary and export** — only writes are role-gated.
- **The `ND` `PayMultiplier` record is orphaned.** The rate lives in `PayrollGenerator::NIGHT_DIFF_RATE`, so editing that record does nothing. Either wire it up or delete the record.
- **Statutory contributions are withheld on every run in a month**, with no proration — intentional, controlled by the per-employee toggles, but worth re-confirming each cycle.

### 3.4 Informational / nice-to-have

- **Multiple active advances have no combined cap** against take-home, and an edit-save collapses several same-labelled "Cash Advance" lines into one (total preserved). Fine functionally; note it.
- **Rest-day classification is shift-basis** (the whole span takes the DTR date's status) while **holiday classification is per calendar day** (per slice). Defensible, but the two use different bases for an overnight shift.
- **Two-level shift resolution** is now consulted **once, at record creation** (the shift snapshot). New code must read the DTR's `scheduled_*` helpers, never the employee.

---

## 4. Suggested remediation order

1. **Deployment item 1** (PDF/Chromium) — decide before the next release; a core feature is non-functional in the image.
2. **M1** (BigDecimal/centavos) — broad correctness; touches generator, calculator, `calculate_final_amounts!`.
3. **M3** (verify statutory bases & current brackets) — regulatory correctness.
4. **§3.3 decisions** — cheap to implement once chosen; the duplicate-payroll one is the riskiest to leave.
5. **L8 / L2 / L3** — small, isolated fixes with direct user impact.
6. **M4 / L4 / L5 / L6 / L7**, deployment items 2–5 — cleanup, hardening; low risk.

Each item is independent and individually testable against the 340-test suite.
