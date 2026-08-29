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
9. [How Pay Is Computed](#9-how-pay-is-computed)
10. [Reports](#10-reports)
11. [Tips and Common Workflows](#11-tips-and-common-workflows)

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

Click **View** on any payroll record to see the payslip. It shows the gross pay
breakdown (basic, overtime, rest day, holiday, night differential, allowance), all
deductions itemised, any **Reimbursements** (additions), and net pay.

Across the top is a row of tiles summarising the time behind those figures. Each
one reports the time worked **and what it comes to in days** — a day being that
employee's own scheduled paid hours, so a full shift reads as `1 day` whether they
are rostered 8 hours or 11.

| Tile | Shows |
|---|---|
| **Gross Presence** | Total time on the clock, and the number of **days worked** — the calendar count that drives the daily allowance |
| **Regular** | Ordinary working time |
| **Holiday/RD** | Time worked on rest days and holidays |
| **Overtime** | All overtime, including overtime worked on rest days and holidays |
| **Night Diff** | Time worked between 10:00 PM and 6:00 AM |
| **Late / UT** | Late plus undertime minutes, with the forgiven share marked |

Two things to know when reading them:

- **The tiles overlap on purpose.** Overtime and Night Differential are premiums
  layered on top of a day, not separate kinds of day, so their minutes are also
  counted under Regular or Holiday/RD. The tiles are not meant to add up to total
  time worked.
- **Overtime on a rest day or holiday is paid within the Holiday/RD figure**, at
  that day's premium rate, not under Overtime Pay. When that happens the Overtime
  tile notes how much (`incl. 2h 00m at premium rates`), so the hours and the peso
  figures can be reconciled.

The **Late / UT** tile reports the *true* lateness, including any minutes waived by
the 5-minute grace, which are marked separately as forgiven. Gross pay always shows
the whole scheduled day; the unforgiven part is charged back as the itemised
**Late / UT** deduction, so net pay is the same as a purely minute-based figure
(see [How Pay Is Computed](#9-how-pay-is-computed)).

### Attendance and Computation

Below the earnings and deductions, the payslip lists **every day in the period** and
what each one paid: the punches, how the day was classified, its own hourly rate, the
worked/late/undertime/overtime/night minutes, and the day's pay.

These rows are a decomposition of the payroll, not a separate calculation — they add up
to the payroll's own earnings. If they ever don't, the payslip says so:

> These days total ₱X but the payroll records ₱Y … re-generate to bring them back in step.

That means the time records were changed after the payroll was generated. Click
**Re-generate** to bring them back into agreement.

Two figures on the payslip are **period-level** and are not attributed to any single
day, so they sit outside this table: the daily **allowance**, and **absent-holiday pay**
for a regular holiday the employee did not work.

### Overriding a Day's Pay

Sometimes a day has to be paid differently from what the punches produce — a shift cut
short by management, an agreed arrangement, a correction that attendance alone cannot
express. Staff can override any single day from the breakdown.

Click the **pencil** on a day's row. You can set either:

- **Minutes** — regular, overtime and night. These are priced through the normal
  multipliers, so the day still earns at that day's proper rate. Preferred, because the
  money stays explainable.
- **Force amount** — a flat peso figure for the whole day, for what the rate table
  cannot express. This **wins** over the minute fields if you fill in both.

A **reason is required**. The system records who set it and when.

Things to know:

- **A blank field means "not overridden", not zero.** Clearing the amount hands the day
  back to the normal computation. To genuinely pay a day nothing, enter `0`.
- **Minutes describe the day whole.** If you set regular minutes and leave overtime
  blank, overtime becomes zero — it does not keep the computed value.
- **You choose the amount, not the classification.** A holiday stays holiday pay and a
  rest day stays rest-day pay; the override only changes how much.
- **An overridden day gets no late/undertime restore** on top. You have already said
  what the day pays.
- **Correcting the punches discards the override.** The day is flagged in amber so it
  can be reviewed and the override re-applied if it still stands — a manual figure is
  never allowed to outlive the attendance it was based on.
- **The payroll is not re-priced until you re-generate it.** Save the override, then
  click **Re-generate**.

Overridden days are marked in blue on the payslip with their figures and reason, and the
Day Pay column shows the computed amount struck through beneath the new one. Printed and
PDF payslips keep that explanation but carry none of the editing controls.

### Re-generating One Payroll

**Re-generate** at the top of the payslip re-runs the calculation for that employee and
period only, from the current time records — no need to re-run the whole company batch.
Use it after correcting punches or setting an override.

Two things to expect:

- The payroll record is **replaced**, so its link changes. You are redirected to the new
  one automatically.
- Only **draft** payrolls can be re-generated. Anything else would be left in place with
  a duplicate created beside it, so the button is hidden and the action refused.

### Printing Payslips

- **Single payslip (PDF):** From the payslip view, use the browser print function or the **Print** button.
- **Bulk PDF:** From the payroll list, apply your filters and click the bulk print button to generate one PDF with all filtered payslips.
- **Mini slips:** A compact format is also available from the payroll detail page.

### Exporting to Excel

Two Excel exports are available from the payroll list toolbar (apply filters first):

- **Export Slips** — fills a company-specific `.xlsx` template from `lib/templates/` with each employee's figures, including the **Reimbursement** row and net pay. If multiple companies are selected, a generic template is used.
- **Download Summary** — a condensed register across all filtered payrolls, useful for bank transfer files or management review.

---

## 9. How Pay Is Computed

This section explains how the system arrives at a peso figure, with worked examples.
Every amount below was produced by running the payroll system itself.

All examples use a **₱800.00 daily rate** and the shift **8:00 AM – 5:00 PM** with an
unpaid break of **12:00 – 1:00 PM**, unless stated otherwise.

### The hourly rate

The daily rate is the unit: it is what **one full scheduled day** of work is worth.
Because pay is calculated by the minute, the daily rate is spread over the hours that
day is actually scheduled for.

```
hourly rate = daily rate ÷ scheduled PAID hours per day

scheduled paid hours = shift span − unpaid break
```

The divisor is **that employee's own scheduled hours, not a flat eight**. An employee
rostered 6:00 AM – 6:00 PM with a one-hour unpaid break works 11 paid hours, so their
hourly rate is the daily rate ÷ 11. A full day of work always pays exactly one daily
rate, whatever the shift length.

| Shift | Unpaid break | Paid hours | Hourly rate | A full day pays |
|---|---|---|---|---|
| 8:00 AM – 5:00 PM | 12:00 – 1:00 PM | 8.00 | ₱100.00 | ₱800.00 |
| 7:30 AM – 4:30 PM | 12:00 – 1:00 PM | 8.00 | ₱100.00 | ₱800.00 |
| 8:00 AM – 4:00 PM | none | 8.00 | ₱100.00 | ₱800.00 |
| 6:00 AM – 6:00 PM | 12:00 – 1:00 PM | 11.00 | ₱72.73 | ₱800.00 |
| 10:00 PM – 7:00 AM | 2:00 – 3:00 AM | 8.00 | ₱100.00 | ₱800.00 |

If a record carries no usable schedule at all, the system falls back to a standard
8-hour day so a rate can always be computed.

### A full ordinary day, step by step

Clock in 8:00 AM, clock out 5:00 PM. The slicer cuts the span at the break, leaving two
paid segments:

| Segment | Minutes | Classification | Amount |
|---|---|---|---|
| 8:00 AM – 12:00 PM | 240 | REGULAR 100% | ₱400.00 |
| 12:00 – 1:00 PM | 60 | *unpaid break* | — |
| 1:00 – 5:00 PM | 240 | REGULAR 100% | ₱400.00 |
| **Gross** | **480 paid** | | **₱800.00** |

### Late and undertime

- **Late has a 5-minute grace.** Arriving 5 minutes late or less is fully forgiven — the
  employee is paid the whole day and nothing is deducted. Past the threshold nothing is
  waived: the 6th late minute costs all 6.
- **Undertime has no grace.** Every minute short of shift end counts from the first one.
- **Neither is counted on rest days or holidays.** There is no scheduled salary to
  restore — premium work is simply paid for the hours actually worked.

Gross pay always shows the **whole scheduled day**. The tardiness then appears as a
single itemized **Late / UT** deduction, so the payslip shows the full salary and
exactly what was taken off rather than a quietly shortened gross. Net pay is identical
either way.

| Attendance | Late | Undertime | Gross | Late / UT | Net effect |
|---|---|---|---|---|---|
| 8:05 AM – 5:00 PM | 5 min | — | ₱800.00 | ₱0.00 | ₱800.00 |
| 8:06 AM – 5:00 PM | 6 min | — | ₱800.00 | −₱10.00 | ₱790.00 |
| 8:00 AM – 4:30 PM | — | 30 min | ₱800.00 | −₱50.00 | ₱750.00 |
| 8:20 AM – 4:40 PM | 20 min | 20 min | ₱800.00 | −₱66.67 | ₱733.33 |

### Overtime

Overtime begins at **shift end** on an ordinary working day, and after **8 paid hours**
on a rest day or holiday (where no shift is scheduled).

Overtime must run **more than 30 minutes** past that point before any of it counts —
overtime is authorised in advance, so a few minutes past shift end is clock-queue time
rather than work. Inside the grace those minutes are not paid. Once the grace is
cleared, **all** the excess is paid at the overtime rate, including the first 30 minutes.

| Clock out | Past shift end | Paid as | Gross |
|---|---|---|---|
| 5:00 PM | — | 480m regular | ₱800.00 |
| 5:15 PM | 15 min | 480m regular *(inside grace)* | ₱800.00 |
| 5:30 PM | 30 min | 480m regular *(inside grace)* | ₱800.00 |
| 5:31 PM | 31 min | 480m regular + 31m at 125% | ₱864.58 |
| 7:00 PM | 2 hrs | 480m regular + 120m at 125% | ₱1,050.00 |

### Night differential

A flat **10% of the base hourly rate** for each minute worked between **10:00 PM and
6:00 AM**, added on top of whatever that hour already earns. Minutes inside the unpaid
break do not count.

It does **not** compound with the day's premium — an hour of darkness is worth the same
on a rest day as on an ordinary day:

```
night hour pays = (day's multiplier + 0.10) × hourly rate
```

Full night shift, 10:00 PM – 7:00 AM with a 2:00 – 3:00 AM break:

| Segment | Minutes | Paid at | Amount |
|---|---|---|---|
| 10:00 PM – 12:00 AM | 120 | REGULAR 100% *(night)* | ₱200.00 |
| 12:00 – 2:00 AM | 120 | REGULAR 100% *(night)* | ₱200.00 |
| 2:00 – 3:00 AM | 60 | *unpaid break* | — |
| 3:00 – 6:00 AM | 180 | REGULAR 100% *(night)* | ₱300.00 |
| 6:00 – 7:00 AM | 60 | REGULAR 100% | ₱100.00 |
| Night differential | 420 | 10% of base rate | ₱70.00 |
| **Gross** | **480 paid** | | **₱870.00** |

### Rest days and holidays

On a rest day or holiday the shift window does not apply — every hour clocked counts,
from whenever the employee started. Rates come from **Pay Multipliers** (see
[Pay Multipliers](#5-pay-multipliers)).

A full day, 8:00 AM – 5:00 PM, with the rest day falling on Sunday:

| Day type | Classified as | Gross |
|---|---|---|
| Ordinary working day | REGULAR 100% | ₱800.00 |
| Rest day | RD 130% | ₱1,040.00 |
| Rest day + 2 hrs overtime | RD + RD-OT | ₱1,378.00 |
| Special non-working holiday | SNWH 130% | ₱1,040.00 |
| Regular holiday | RH 200% | ₱1,600.00 |
| Regular holiday + 2 hrs overtime | RH + RH-OT | ₱2,120.00 |
| Regular holiday on a rest day | RH-RD 260% | ₱2,080.00 |
| Regular holiday, absent, **present** the day before | day-before rule | ₱800.00 |
| Regular holiday, absent, **absent** the day before | not qualified | ₱0.00 |

**The day-before rule** pays one full daily rate to an employee who was absent on a
**regular holiday**, provided they were present on the last scheduled working day before
it. The system looks up to 14 days back, including into the previous pay period. It does
not apply to special non-working days, or when the holiday falls on the employee's rest
day.

### Allowance

The daily allowance is paid for each **day actually worked** and added to gross.
Incomplete records draw no allowance — the day was never established as worked.

```
allowance = allowance per day × days worked
```

For example, a period containing 2 complete records and 1 incomplete record at a ₱100
daily allowance gives **days worked = 2** and **allowance = ₱200.00**.

### Gross and net

```
gross = basic + overtime + rest day + holiday + night differential + allowance

net   = max( gross − deductions , 0 ) + reimbursements
```

Two things follow from that formula:

- **Net pay never goes negative.** Deductions beyond the salary are not carried forward
  automatically.
- **Reimbursements are added after the zero floor**, and are never part of gross. A
  refund is always paid in full, even when deductions have zeroed out the salary, and it
  never affects a contribution basis.

### Rounding

Pay is calculated by the minute, so individual figures rarely land on an exact centavo.
Each component — basic, overtime, rest day, holiday, night differential, allowance — is
**rounded to centavos first**, and gross is the total of those rounded figures.

That means **the lines on a payslip always add up to the printed total**. If you sum the
earnings column by hand you will get the gross exactly, and the same for the deductions
column against total deductions.

> Payrolls generated before this rule was introduced kept unrounded component values, so
> their earnings lines can differ from the printed gross by a centavo. Re-generate the
> period to correct it.

### Worked example — six days with contributions

Five ordinary days plus one regular holiday worked, all three statutory contributions on:

| Line | Basis | Amount |
|---|---|---|
| Basic pay | 5 days at 100% | ₱4,000.00 |
| Holiday pay | 1 regular holiday worked at 200% | ₱1,600.00 |
| **Gross** | | **₱5,600.00** |
| SSS | last month's total gross bracket | −₱1,050.00 |
| PhilHealth | 2.5% of ₱800 × 26 | −₱520.00 |
| Pag-IBIG | bracket amount | −₱200.00 |
| **Total deductions** | | **−₱1,770.00** |
| **Net pay** | | **₱3,830.00** |

PhilHealth and Pag-IBIG are computed against a monthly basis of **daily rate × 26**. SSS
is computed against **last month's actual total gross** — every payroll that started in
that month, added together — because pay periods here are short, and any single run
would place the employee in a far lower bracket than they belong in. New hires with no
history fall back to daily rate × 26.

Note that the basis is monthly but the contribution is charged **per payroll run**. There
is no automatic once-a-month guard, so leaving the switches on across several runs in one
month will withhold several times.

### Worked example — the zero floor and a reimbursement

One day worked, a ₱5,000 deduction, and a ₱250 reimbursement:

| Line | Amount |
|---|---|
| Gross | ₱800.00 |
| Deductions | −₱5,000.00 |
| Subtotal — floored at zero, not −₱4,200 | ₱0.00 |
| Reimbursement — added after the floor | +₱250.00 |
| **Net pay** | **₱250.00** |

### Worked example — cash advance capped at available pay

One installment is collected per payroll run, but it is **capped at available pay** — it
can never collect more than the employee has left, and never pushes net pay below zero.
Advances can also be paused or set to skip the next run. Deleting a payroll refunds any
installments it collected.

| Scenario | Gross | Collected | Net | Advance balance |
|---|---|---|---|---|
| 3 days worked, ₱1,200 installment | ₱3,200.00 | −₱1,200.00 | ₱2,000.00 | ₱5,000 → ₱3,800 |
| 1 day worked, ₱1,200 installment *(capped)* | ₱800.00 | −₱800.00 | ₱0.00 | ₱5,000 → ₱4,200 |

---

## 10. Reports

### Attendance Report

Go to **Reports > Attendance**. Select a company and date range to generate a summary showing each employee's present days, absences, late instances, and total hours worked.

---

## 11. Tips and Common Workflows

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
