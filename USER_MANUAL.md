# Payroll SMT — User Manual

## Overview

Payroll SMT is a web-based payroll management system for Philippine multi-company operations. It covers the full payroll cycle: managing employees and shifts, importing or entering daily time records, automatically computing time-based pay (overtime, night differential, holidays, rest days), applying deductions, and generating payslips or Excel exports.

Supported companies: A&W, DJWA Enterprises and Home, JustWin, Master Cement Trading, Pharmacare, Sablayan Modern Traders, San Mariano Trading, SMT Properties, Southern Mindoro Traders and Builders Depot.

---

## Table of Contents

1. [Employees](#1-employees)
2. [Shifts](#2-shifts)
3. [Daily Time Records](#3-daily-time-records)
4. [Holidays](#4-holidays)
5. [Pay Multipliers](#5-pay-multipliers)
6. [Deductions](#6-deductions)
7. [Government Deduction Brackets](#7-government-deduction-brackets)
8. [Payroll](#8-payroll)
9. [Reports](#9-reports)
10. [Tips and Common Workflows](#10-tips-and-common-workflows)

---

## 1. Employees

### Adding an Employee

1. Go to **Employees** and click **New Employee**.
2. Fill in **Basic Information**:
   - **Name** and **Employee ID** (person_id — must be unique, used for DTR import matching)
   - **Company** and **Status of Employment** (Regular, Probationary, or Contractual)
3. Fill in **Pay Information**:
   - **Basic Rate (per day)** — the daily wage used for all payroll calculations
   - **Allowance (per day)** — added to gross pay for each day the employee is present
4. Assign a **Shift** (see [Shifts](#2-shifts)):
   - Select a **Group Shift Template** from the dropdown. This is the recommended approach. The template's times take priority over the individual fields below.
   - Alternatively, enter **Individual Times** (shift start/end, break start/end, schedule name) if the employee is not on a shared template.
5. Select **Work Days** — tick each day the employee is expected to work. Rest days are computed automatically from the remaining days.
6. Choose a **Payment Method** (e.g. Cash or Landbank ATM — the list is managed under *Settings → Payment Methods*). This drives the payment-method filter and batching on payroll exports, and the icon shown on employee/payroll lists.
7. Click **Save Employee**.

> **Managing payment methods (admin):** Go to **Settings → Payment Methods** to add or edit methods. Enter a **Name** (required) and, optionally, a Bootstrap **icon** name and a **color**; leave those blank for sensible defaults. New methods appear immediately in the employee form and the payroll filter/batching. A method that any employee is still using cannot be deleted — reassign those employees or mark the method inactive first.

### Editing and Deactivating

- Click an employee's name or **Edit** to update their record.
- Employees have an **active** flag. Inactive employees are excluded from new payroll batches but their history is preserved. Prefer deactivating over deleting.
- **Delete** is irreversible — it removes all associated DTRs and payrolls.

### Assigning Recurring Deductions

From the employee's detail page, assign deduction types that should apply automatically on every payroll run. See [Deductions](#6-deductions) for how to define types first.

### Cash Advances (installment loans)

Manage installment loans from the employee's detail page (**Cash Advances** section). Unlike a one-off deduction, an advance is repaid in fixed installments across several payrolls until the balance is cleared.

- **Add** — enter a **Principal** (total borrowed) and a **Per-period installment**. One installment is then deducted automatically each time payroll is generated; the balance counts down and the advance is marked **Paid off** at zero. The final installment auto-caps at the remaining balance. On the payslip it appears as a **Cash Advance** (Company Specifics), not a miscellaneous line.
- **Edit** — change the installment amount or description anytime while active. The **principal** can only be changed while nothing has been collected yet; once installments exist it is locked (to keep the balance in step with the ledger).
- **Pause / Resume** — pause an advance indefinitely (no installments collected) and resume it later. A **Paused** badge shows while paused.
- **Skip next** — skip just the next payroll's installment; it resumes automatically on the following run. Skipping only extends the term — the balance and installment amount are unchanged.
- **Cancel** stops all future installments (keeps history); **Remove** is available only before any installment has been collected.

> Deleting a payroll that already collected an installment automatically **refunds** it back to the advance's balance (and re-opens a paid-off advance), so re-generating a period stays correct.

---

## 2. Shifts

Shifts define a standard working schedule and are shared across multiple employees.

### Creating a Shift

1. Go to **Shifts** and click **New Shift**.
2. Enter a **Name** (e.g., "Day Shift", "Night Shift").
3. Set **Shift Start**, **Shift End**, **Break Start**, and **Break End** times.
4. Save.

### Assigning to Employees

Select the shift from the **Assign to Group Shift Template** dropdown on the employee form. All employees on the same template automatically reflect any changes to the template without needing individual edits.

> **Overnight shifts** are supported. If shift end is earlier than shift start, the system treats the shift as crossing midnight.

---

## 3. Daily Time Records

Daily Time Records (DTRs) are the attendance entries — clock-in and clock-out — that all pay calculations are based on.

### Manually Adding a DTR

1. Go to **Daily Time Records** and click **New Daily Time Record**.
2. Select the employee, date, clock-in time, and clock-out time.
3. Save.

On save, the system automatically runs the time slicer (see below) and computes all derived figures.

### Importing DTRs

1. From the Daily Time Records page, click **Import**.
2. Upload your file (Excel or CSV). Expected columns: `person_id`, `date` (MM/DD/YYYY), `clock_in`, `clock_out`.
3. Each row is matched to an employee by `person_id`. Unmatched rows are skipped with a warning.

### Editing a DTR

Click **Edit** on any DTR to correct clock-in/out values. The system re-runs the time slicer on save.

### What the system computes per DTR

When a DTR is saved, the **Time Slicer** splits the clock-in/out span into pay segments called **Time Slices**. Each slice covers a contiguous block of time with a single pay classification. The slicer inserts boundary points at:

- Shift start and shift end
- Break start and break end (break time is excluded from pay)
- 10:00 PM and 6:00 AM (night differential boundaries)
- Midnight (date change)

Each slice gets a **multiplier code** (e.g., `REGULAR`, `OD-OT`, `RH-RD-OT`) that drives the pay rate during payroll generation.

**The schedule is frozen onto the record when it is created.** A time record is
evidence of a day already worked, so editing a shift template (or an employee's
hours) later never re-prices a past day. Records created *after* the change pick
up the new schedule, as expected.

**On rest days and holidays the shift window does not apply.** No shift is
scheduled on those days — the employee was called in specially — so work is paid
from the actual clock-in (not clipped to the shift start), and overtime begins
after **8 paid hours** rather than at the shift end.

The DTR record stores these computed totals:

| Field | What it tracks |
|---|---|
| `late_minutes` | The **true** minutes from scheduled start to actual clock-in. Lateness within the 5-minute grace is recorded here but fully forgiven (see `late_forgiven_minutes`) — it is *not* zeroed out, so the payslip can explain the day honestly. 0 on rest days and holidays. |
| `late_forgiven_minutes` | The share of `late_minutes` waived by the grace. Restored into pay but never deducted, so a within-grace arrival is paid the full day. Past the threshold nothing is waived — the 6th late minute costs all 6. |
| `undertime_minutes` | Minutes short of shift end. **No grace period** — every minute counts from the first. 0 on rest days and holidays. |
| `overtime_minutes` | Minutes past the overtime line that qualify as overtime (30-minute minimum threshold). The line is shift end on an ordinary day, and 8 paid hours on a rest day or holiday. |
| `night_diff_minutes` | Total minutes worked between 10:00 PM and 6:00 AM |
| `holiday_minutes` | Total minutes worked that fall on a defined holiday |
| `abnormal_situation` | Exception flags for the day — `Late`, `UT`, `OT`, `Holiday`, `Absent`, or `Incomplete` |

### Incomplete records

A record missing a clock-in **or** a clock-out is flagged **Incomplete** and is
**skipped by payroll entirely** — it is not a day worked, it draws no allowance,
and it does not count as attendance for the day-before holiday rule. This is a
data-entry gap, not an absence, so it is flagged separately from a genuine
absence.

Find them with the **Incomplete** status filter on the Daily Time Records list;
they are also badged in red on the row. When you generate payroll, the
confirmation message tells you how many were skipped. Fix the punches and
re-generate to pay those days.

---

## 4. Holidays

### Adding a Holiday

1. Go to **Holidays** and click **New Holiday**.
2. Enter the **Date**, **Name**, and **Holiday Type**:
   - **Regular Holiday** — employee gets 200% pay if worked; 100% of daily rate if absent but present the prior working day
   - **Special Non-Working Day** — employee gets 130% pay if worked; no pay if absent (no-work, no-pay rule)
3. Save.

Each date can only have one holiday. The holiday type determines which Pay Multiplier is applied to time slices that fall on that day.

---

## 5. Pay Multipliers

Pay Multipliers define the rate applied to each time slice category. They are seeded with the correct DOLE-mandated rates and should not need to be changed under normal circumstances.

| Scenario | Code | Rate |
|---|---|---|
| Regular work | REGULAR | 1.00× |
| Overtime (regular day) | OD-OT | 1.25× |
| Rest day | RD | 1.30× |
| Overtime on rest day | RD-OT | 1.69× |
| Special non-working holiday | SNWH | 1.30× |
| Overtime on special NWH | SNWH-OT | 1.69× |
| Special NWH on rest day | SNWH-RD | 1.50× |
| Overtime on special NWH on rest day | SNWH-RD-OT | 1.95× |
| Regular holiday (worked) | RH | 2.00× |
| Overtime on regular holiday | RH-OT | 2.60× |
| Regular holiday on rest day | RH-RD | 2.60× |
| Overtime on regular holiday on rest day | RH-RD-OT | 3.38× |

Night differential (+10%) is calculated on top of whichever base rate applies, as required by Art. 86 of the Labor Code.

---

## 6. Deductions

This module manages company-defined deductions (loans, cash advances, rice subsidies, etc.). Government contributions are handled separately — see [Government Deduction Brackets](#7-government-deduction-brackets).

### Creating a Deduction Type

1. Go to **Deductions** and click **New Deduction**.
2. Enter:
   - **Name** (must be specific — generic names like "Deduction" or "Test" are rejected)
   - **Amount Type**: **Fixed** (flat amount per period) or **Percentage** (of gross pay)
   - **Amount** (the flat value or percentage rate)
3. Save.

### Activating and Deactivating

Each deduction has an **active** flag. Inactive deductions are hidden from the payroll generator's deduction list. Use this to suspend a deduction temporarily without deleting it.

### Assigning to Employees

From an employee's detail page, assign which deduction types apply to that employee by default. These are stored as the employee's default deductions and will be pre-selected when generating their payroll.

### Deductions Worksheet

The **Deductions Worksheet** (Deductions → *Deductions Worksheet*) is the staging area you use **before generating payroll**. It lists every active employee, grouped by company, and shows exactly what will be deducted from — and added to — each person's pay for the period.

**Filters (top of the page):**
- **Start / End date** — the payroll period you are previewing.
- **Companies** — leave empty for all, or pick one or more.

**Per employee, each row shows:**
- **Deductions for this period** — standing (recurring) deductions, staged one-offs, and cash-advance installments, each as a pill with its amount. Reimbursements appear as **green pills with a `+`**.
- **Gov.** — toggle SSS / PhilHealth / Pag-IBIG on or off for this employee (saved instantly; carries over to future runs).
- **Fixed total** — the sum of deductions for the row (reimbursements are excluded, since they add to pay).

**Adding a one-off (the "Add one-off" column):**
1. Open the dropdown and choose one of:
   - A **catalog deduction** (from your Deductions list — fixed ones auto-fill the amount),
   - A **Company Specific** item (Cash Advance, Rice, Materials, Groceries, Overpayment),
   - **✏ Custom…** — type any description, or
   - **+ Reimbursement…** — type a reason for an amount that will be **added** to pay (a refund such as Transport or Supplies).
2. Enter the amount and click **Add**. The pill appears immediately; click the **×** on a pill to remove a staged one-off.

**Reset One-offs** clears all staged one-off deductions and reimbursements for the current filter (standing deductions and cash advances are untouched).

Staged one-offs and reimbursements are applied automatically when you generate payroll for the matching period.

---

## 7. Government Deduction Brackets

This module stores the contribution tables for SSS, PhilHealth, and Pag-IBIG. The system uses these tables to compute each employee's statutory deduction during payroll generation.

### Current rates (2025/2026)

| Contribution | Basis | Employee Share |
|---|---|---|
| SSS | Last month's actual gross (falls back to `basic_rate × 26` for new hires) | 5% of Monthly Salary Credit, capped at ₱1,750 |
| PhilHealth | `basic_rate × 26` (projected monthly) | 2.5%, min ₱250, max ₱2,500 |
| Pag-IBIG | `basic_rate × 26` (projected monthly) | 1% if ≤ ₱1,500/month; flat ₱200 if > ₱1,500/month |

### Updating Brackets

When the government publishes new SSS, PhilHealth, or Pag-IBIG tables:

1. Go to **Gov Deduction Brackets**.
2. Edit or replace the relevant brackets (floor, ceiling, and contribution amount).
3. Changes take effect on the next payroll run.

---

## 8. Payroll

### Generating a Payroll Batch

1. Go to **Payroll** and click **New Payroll Batch** (collapses open at the top of the page).
2. Set the **Cut-off Start** and **Cut-off End** dates.
3. Toggle the **Statutory Contributions** switches (SSS, PhilHealth, Pag-IBIG are on by default).
4. Under **Standard Deductions**, all active non-statutory deductions are listed with their default amounts. You can:
   - Uncheck a deduction to exclude it from this batch
   - Override the amount for this batch without changing the deduction's master setting
5. Select one or more **Target Companies**.
6. Optionally filter by **Payment Method** (All, or any single method such as Landbank ATM or Cash).
7. Click **Run Batch Generation**.

The generator will, for each active employee in the selected companies:
- Pull all DTRs for the period and sum their time slices into pay buckets (basic, overtime, holiday, rest day, night differential)
- Compute **absent holiday pay**: for each regular holiday in the period where the employee has no DTR but was present on the last scheduled work day before the holiday, add one day's basic rate (DOLE day-before rule — the system looks up to 14 days back, including into the prior period)
- Add the daily allowance for each day present
- Apply all selected deductions and statutory contributions
- Create a `draft` payroll record

Re-running the generator for the same period and company safely replaces existing drafts.

### Viewing the Payroll List

The payroll index shows all records filtered by company, date range, and payment method. Each row displays the employee name, company, period, gross pay, total deductions, and net pay.

The table is **paginated at 25 rows**. The Payslips / Gross / Deductions / Net Pay
tiles above it always cover the **whole filtered period**, not just the page you
are looking at — as do the Download Summary, Combined Summary, and Print buttons.
Only the row checkboxes are per-page: tick boxes select from the visible page.

Your filters are remembered between visits, so returning from the navbar restores
the period you were last working on.

### Editing a Payroll

Open a payroll and click **Edit** to manually adjust any line before finalising:

- **Statutory Contributions** — SSS, PhilHealth, Pag-IBIG amounts
- **Government Loans** — SSS Loan, Pag-IBIG Loan
- **Company Specifics** — Cash Advance, Rice Deduction, Materials, Groceries, Overpayment
- **Miscellaneous** — free-form deduction rows (click **Add Row** to add any description + amount)
- **Reimbursements** — free-form rows that **add** to pay (e.g. Transport, Supplies). Click **Add Row**, enter a reason + amount. These are refunds, so they are added to net pay and are *not* part of gross (they don't affect SSS/statutory bases).

Click **Update & Recalculate Payroll** to save. Net pay is recalculated automatically.

> **Reimbursements can also be staged on the Deductions Worksheet.** In the "Add one-off" dropdown pick **+ Reimbursement…**, type a reason and amount. It shows as a green pill and is applied when payroll is generated.

### Viewing a Payslip

Click **View** on any payroll record to see the payslip. It shows the gross pay breakdown (basic, overtime, holiday, absent holiday pay, allowance), all deductions itemised, any **Reimbursements** (additions), and net pay. A **Late** tile shows total late minutes and their peso equivalent **for reference only** — because pay is minute-based, lateness is already reflected in basic pay and is never deducted twice.

### Printing Payslips

- **Single payslip (PDF):** From the payslip view, use the browser print function or the **Print** button.
- **Bulk PDF:** From the payroll list, apply your filters and click the bulk print button to generate one PDF with all filtered payslips.
- **Mini slips:** A compact format is also available from the payroll detail page.

### Exporting to Excel

Two Excel exports are available from the payroll list toolbar (apply filters first):

- **Export Slips** — fills a company-specific `.xlsx` template from `lib/templates/` with each employee's figures, including the **Reimbursement** row and net pay. If multiple companies are selected, a generic template is used.
- **Download Summary** — a condensed register across all filtered payrolls, useful for bank transfer files or management review.

---

## 9. Reports

### Attendance Report

Go to **Reports > Attendance**. Select a company and date range to generate a summary showing each employee's present days, absences, late instances, and total hours worked.

---

## 10. Tips and Common Workflows

### Standard End-of-Period Payroll Workflow

1. Ensure all DTRs for the period are imported or entered and the times look correct.
2. Verify that any holidays in the period are entered in **Holidays**.
3. Go to **Payroll > New Payroll Batch**, set the date range, select target companies, and configure deductions.
4. Click **Run Batch Generation**. Review the generated records.
5. Open individual payrolls to check figures and make any manual adjustments.
6. Print or export as needed.

### Updating Government Contribution Tables

When SSS, PhilHealth, or Pag-IBIG publish revised tables:

1. Go to **Gov Deduction Brackets**.
2. Edit or replace the affected brackets.
3. The next payroll batch will use the new values.

### Adding a New Employee Mid-Period

Create the employee record, assign their shift, and set their default deductions before generating payroll. Only DTRs from their start date onward will be included — confirm no earlier DTRs were imported for them.

### Overriding a Deduction Amount for One Period Only

In the **New Payroll Batch** form, each standard deduction shows an editable amount field. Change the amount there to override it for this batch only — the master deduction record is not affected.
