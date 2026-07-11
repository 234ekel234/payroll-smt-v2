# Code Audit & Technical Reference — payroll_smt

> **Date:** 2026-07-11 (re-audit; supersedes 2026-06-13)
> **Scope:** Full application code (`app/`, key `config/`, `db/schema.rb`), including this cycle's additions: reimbursements, admin-managed payment methods, cash-advance pause/skip/edit, display-only late summary, Excel payslip changes.
> **Stack:** Ruby 3.2.2 · Rails 8.1 · PostgreSQL 16 · importmap/Dart Sass · Grover (PDF) · RubyXL (Excel) · PaperTrail (audit) · Pagy.
> **Tests:** 237 test blocks, suite green.

This document (1) documents how the system is built and (2) audits it — strengths, then findings ranked by severity. It complements `CLAUDE.md`, `README.md`, `USER_MANUAL.md`, `ROADMAP.md`.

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

**L1 — `late_ut_amount` still not editable via the form.** *(unchanged)*
`COLUMN_MAP` includes `late_ut_amount` and `Payroll#late_ut_amount` reads it, but `amount_field_params` still does not permit it (0 occurrences). It can never be entered/edited on the payroll form. Add `:late_ut_amount` to the permit list or remove it from `COLUMN_MAP`.

**L2 — Excel gross pay is now a text string, not a number.** *(new)*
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

### 3.3 Informational / nice-to-have

- **Multiple active advances have no combined cap** against take-home, and an edit-save collapses several same-labelled "Cash Advance" lines into one (total preserved). Fine functionally; note it.
- **Night differential rate is hardcoded** (`* 0.10` in `PayrollGenerator`) instead of a `PayMultiplier`.
- **No DB-level uniqueness** on `DailyTimeRecord (employee_id, date)`.
- **Two-level shift resolution** remains subtle — keep new code going through the `effective_*` helpers.

---

## 4. Suggested remediation order

1. ~~**M2** (cash-advance over-collection)~~ — ✅ fixed.
2. **M1** (BigDecimal/centavos) — broad correctness; touches generator, calculator, `calculate_final_amounts!`.
3. **M3** (verify statutory bases & current brackets) — regulatory correctness.
4. **L1 / L2 / L3** — small, isolated fixes/clarifications with direct user impact.
5. **M4 / L4 / L5 / L6 / L7** — cleanup and clarity; low risk.

Each item is independent and individually testable against the 237-test suite.
