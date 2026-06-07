# Deductions Refactor — Migration Plan (Option A: Unified Line Items)

> ## ✅ COMPLETED 2026-06-07 — all 5 phases shipped
> `PayrollDeduction` line items are now the single source of truth; the 11 hardcoded
> columns were dropped from `payrolls`. Adding a new deduction type no longer needs a
> migration. Phase commits: `9a123f7` (1–2), `9765832` (3), `4dc627c` (4), `0edca91` (5).
> The sections below are the original plan, kept as a record of the approach.
>
> **Key landing points in the code:**
> - `app/models/concerns/deduction_categories.rb` — `CATEGORIES`, `STATUTORY_KINDS`, `COLUMN_MAP`, `LABEL_POSITIONS`
> - `app/models/payroll.rb` — `apply_amount_fields`, `apply_statutory_deductions`, `calculate_final_amounts!`, line-item getters
> - `app/controllers/payrolls_controller.rb` — `amount_field_params`
> - `lib/tasks/deductions.rake` — `tag_masters`, `reconcile` (the one-time `backfill` was removed in Phase 5)

**Goal:** Make `PayrollDeduction` the single source of truth for every deduction. Eliminate the hardcoded payroll columns and the double-counting guard, so new deduction types never require a migration.

**Strategy:** Expand → Migrate → Contract. The app stays fully working after every phase; we only drop old columns once the new path is proven.

---

## 0. Background — what we're replacing

**Three parallel systems today:**

1. `Deduction` master → snapshotted as `PayrollDeduction` (amount, note, optional deduction_id)
2. **Hardcoded payroll columns** (manual entry): `cash_advance`, `rice_deduction`, `materials_deduction`, `groceries_deduction`, `sss_loan`, `hdmf_loan`, `late_ut_amount`, `overpayment`
3. **Statutory columns** (computed): `sss_amount`, `phic_amount`, `hdmf_amount` — *also* duplicated as `note: "Statutory"` line items (display only)

**The pain:** `Payroll#calculate_final_amounts!` must sum fixed columns **plus** `payroll_deductions WHERE note != 'Statutory'` to avoid double-counting. Statutory line items are matched by `name ILIKE "%SSS%"`. Adding a deduction type = a new column + edits in 5 view/service files.

**Every place that reads the columns (must all be updated):**
- `app/views/payrolls/show.html.erb` (lines ~122–131)
- `app/views/payrolls/_payslip.html.erb` (lines ~40–49)
- `app/views/payrolls/_mini_slip.html.erb` (lines ~30–33)
- `app/services/excel_payroll_generator.rb` (lines ~88–98)
- `app/services/excel_summary_generator.rb` (lines ~375–385)

---

## 1. Target model

```
Deduction (template)
  name, default_amount, amount_type (fixed|percentage),
  category (enum), statutory_kind (enum: none|sss|phic|hdmf), active

PayrollDeduction (snapshot — the ONLY thing summed into total_deductions)
  payroll, deduction (optional), amount,
  category (enum), label (string, frozen display name), position (int)
```

**`category` enum** (on both `Deduction` and `PayrollDeduction`):

| category | replaces today's | computed? |
|---|---|---|
| `statutory` | `sss_amount`, `phic_amount`, `hdmf_amount` | yes (PayrollCalculator) |
| `government_loan` | `sss_loan`, `hdmf_loan` | manual |
| `cash_advance` | `cash_advance` | manual |
| `goods` | `rice_deduction`, `materials_deduction`, `groceries_deduction` | manual |
| `adjustment` | `late_ut_amount`, `overpayment` | computed/manual |
| `standard` | existing `Deduction` line items | manual |

`label` is frozen at snapshot time so renaming a `Deduction` master never rewrites history. `position` drives payslip ordering.

---

## 2. Phase 1 — Expand (add new structure, change nothing)

**Migration `add_category_to_payroll_deductions`:**
- `add_column :payroll_deductions, :category, :integer` (nullable for now)
- `add_column :payroll_deductions, :label, :string`
- `add_column :payroll_deductions, :position, :integer, default: 0`
- `add_index :payroll_deductions, [:payroll_id, :category]`

**Migration `add_category_to_deductions`:**
- `add_column :deductions, :statutory_kind, :integer, default: 0, null: false` (0 = none)
- (reuse existing `category` string col, or add an integer `category` enum — decide: existing `category` is a free-text string; safest is a new `category_kind` integer to avoid clobbering.)

Add the enums to the models. **Do not change `calculate_final_amounts!` yet.** Deploy. App behaves identically.

---

## 3. Phase 2 — Backfill historical data (idempotent)

Goal: for **every existing payroll**, materialize each non-zero hardcoded column as a `PayrollDeduction` row, so the line items alone reproduce the existing `total_deductions`. **Processed payrolls must keep their exact stored numbers** — we assert this at the end.

Write as a migration (or `rake deductions:backfill`) so it's repeatable:

```ruby
COLUMN_MAP = {
  sss_amount:          { category: :statutory,       label: "SSS",          statutory_kind: :sss },
  phic_amount:         { category: :statutory,       label: "PHIC",         statutory_kind: :phic },
  hdmf_amount:         { category: :statutory,       label: "HDMF",         statutory_kind: :hdmf },
  sss_loan:            { category: :government_loan,  label: "SSS Loan" },
  hdmf_loan:           { category: :government_loan,  label: "HDMF Loan" },
  cash_advance:        { category: :cash_advance,     label: "Cash Advance" },
  rice_deduction:      { category: :goods,            label: "Rice" },
  materials_deduction: { category: :goods,            label: "Materials" },
  groceries_deduction: { category: :goods,            label: "Groceries" },
  late_ut_amount:      { category: :adjustment,       label: "Late / UT" },
  overpayment:         { category: :adjustment,       label: "Overpayment" },
}

Payroll.find_each do |p|
  # Idempotency: clear previously-backfilled rows for these categories,
  # but DO NOT touch existing :standard line items.
  p.payroll_deductions.where(category: [:statutory, :government_loan, :cash_advance, :goods, :adjustment]).delete_all

  # Drop the old display-only "Statutory" duplicates (they become real rows now)
  p.payroll_deductions.where(note: "Statutory").delete_all

  pos = 100
  COLUMN_MAP.each do |col, meta|
    amt = p[col].to_f
    next if amt.zero?
    p.payroll_deductions.create!(
      category: meta[:category], label: meta[:label],
      amount: amt, note: meta[:label], position: (pos += 1)
    )
  end
end
```

**Verification gate (must pass before Phase 3):**

```ruby
# Sum of ALL line items should now equal the stored total_deductions, ± rounding
Payroll.find_each do |p|
  recomputed = p.payroll_deductions.sum(:amount)            # note: ALL rows now
  stored     = p.total_deductions.to_f
  raise "MISMATCH ##{p.id}: #{recomputed} vs #{stored}" if (recomputed - stored).abs > 0.01
end
puts "All payrolls reconcile."
```

Existing `:standard` line items were already counted in the old total, so they're left intact; statutory/manual columns are added once. The `note != 'Statutory'` exclusion in the old code means the old display-only statutory rows were never summed — we delete them and re-add statutory as real summed rows, which is why we also subtract... → **confirm with the gate above**, which is the real safety net.

---

## 4. Phase 3 — Switch the write path

**`Payroll#apply_all_deductions` / `apply_statutory_deductions`:**
- Statutory: create real `PayrollDeduction` rows with `category: :statutory` (look up master by `statutory_kind`, **not** `name ILIKE`). No more writes to `sss_amount`/`phic_amount`/`hdmf_amount` (keep columns populated in parallel for one release if you want belt-and-suspenders, see Phase 5).
- Manual columns (cash_advance, rice, etc.): the payroll form submits them as line items instead of column params.

**`Payroll#calculate_final_amounts!` becomes simply:**

```ruby
def calculate_final_amounts!
  total = payroll_deductions.sum(:amount).round(2)
  update_columns(
    total_deductions: total,
    net_pay: [(gross_pay.to_f - total), 0].max.round(2)
  )
end
```

No fixed-column sum, no `note != 'Statutory'` guard. Add helper scopes for display: `payroll.payroll_deductions.statutory.sum(:amount)`, etc.

**`total_statutory`** → `payroll_deductions.statutory.sum(:amount)`.

---

## 5. Phase 4 — Switch the read path (views + Excel)

Replace every `payroll.<column>` read with grouped line items. Pattern for the payslip "LESS:" block:

```erb
<% payroll.payroll_deductions.order(:position).each do |d| %>
  <tr><td><%= d.label.upcase %>:</td>
      <td align="right"><%= number_to_currency(d.amount, unit: "") %></td></tr>
<% end %>
```

For the Excel generators (which currently write fixed cells per column), either:
- keep a fixed row layout but source values from `payroll.payroll_deductions.statutory.sum`, `.where(category: :goods).sum`, etc. (least template churn), **or**
- switch to dynamic rows (more flexible, more template work).

Recommend the **scoped-sum** approach first to minimize template risk; revisit dynamic rows later. Update all 5 files listed in §0.

---

## 6. Phase 5 — Contract (drop the columns)

Only after Phases 3–4 are deployed and verified in production for one payroll cycle:

**Migration `remove_deduction_columns_from_payrolls`** — drop:
`sss_amount, phic_amount, hdmf_amount, sss_loan, hdmf_loan, cash_advance, rice_deduction, materials_deduction, groceries_deduction, late_ut_amount, overpayment`

Keep `total_deductions`, `net_pay`, `gross_pay` (still real columns).

Remove the now-dead safety helpers (`def sss_loan; self[:sss_loan].to_f; end`, etc.) from `Payroll`.

---

## 7. Testing checklist

- [ ] Backfill reconciliation gate passes on a copy of production data
- [ ] Re-generate a draft payroll → `total_deductions` matches the pre-refactor value
- [ ] Statutory lookup works via `statutory_kind` (no `name ILIKE`)
- [ ] Payslip (HTML), mini-slip, PDF, Excel payslip, Excel summary all render correct numbers
- [ ] Re-running `apply_all_deductions` twice does not double rows (idempotency)
- [ ] A brand-new deduction category can be added with **no migration**
- [ ] `bin/rails test` green

## 8. Rollback

- Phases 1–2 are additive → safe to leave in place.
- Phase 3–4: revert the model/view commits; columns are still populated if you ran Phase 3 in "parallel write" mode. Recommend keeping parallel writes for one release precisely so Phase 5 is the point of no return.
- Phase 5 is irreversible without a column-restore migration + re-backfill from line items (which is itself easy since line items are now authoritative).

---

## Order of operations (smallest safe commits)

1. Phase 1 migrations + enums (no behavior change)
2. Backfill rake task + reconciliation gate (run, verify, **don't delete anything**)
3. Write path: statutory by `statutory_kind`, simplify `calculate_final_amounts!`, parallel-write columns
4. Read path: views + Excel via scoped sums
5. Soak one cycle → drop columns + remove dead helpers
