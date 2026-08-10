# Payroll & HR System — Feature Overview

A custom-built Payroll & HR solution that simplifies employee management, attendance
tracking, and payroll computation. Built for accuracy, transparency, security, and
multi-company operations.

---

## At a Glance

- ✅ **Dashboard** with company breakdowns, deductions breakdown, and key figures at a glance
- ✅ Automatic payroll computation — gross pay, overtime, night differential, holidays, rest days
- ✅ Handles overlapping pay conditions (e.g. *holiday + overtime + rest day* in one shift)
- ✅ Automatic government deductions (SSS, PhilHealth, Pag-IBIG)
- ✅ Manual deductions, one-off deductions, and installment-based cash advances
- ✅ Attendance import from spreadsheets and Google Sheets
- ✅ Professional payslips — printable PDF and Excel; payroll summary split per company
- ✅ Multi-company support in one system
- ✅ Flexible pay cycles (weekly, bi-weekly, or custom — even every few days)
- ✅ **Secure sign-in with role-based access** (Admin / HR / Viewer)
- ✅ **Full audit trail** — who changed what, and when
- ✅ 13th-month pay report
- ✅ Built-in user manual

---

## 1. Dashboard

The landing page after sign-in — an at-a-glance overview of the whole operation:

- **Key figures**: active employees, number of companies, payslips and net pay for the
  period, pending deductions, and outstanding cash-advance balances
- **Company breakdown** — employees, payslips, gross, deductions, and net pay per company,
  with totals
- **Deductions breakdown** — total deductions split by type (statutory, government loans,
  cash advances, goods, adjustments, other) with proportions
- **Recent payrolls**, **upcoming holidays**, and **action items** (pending deductions and
  active cash advances)
- **Recent activity** feed (for admins) showing the latest changes
- **Powerful filters** — by company, date range, and status, plus quick presets
  (this/last month, this/last year, all time)

## 2. Employee Management

- Store complete employee profiles — name, ID, company, pay rate, daily allowance,
  employment status, and payment method (Cash or Landbank ATM)
- **Government ID numbers** — SSS, PhilHealth, Pag-IBIG, and TIN, shown on the profile
  and payslips
- Define each employee's work schedule: shift times, break times, work days, and rest days
- Reusable **shift templates** so common schedules can be applied across many employees
- **Per-employee profile hub** — payroll history (with lifetime net-pay total), pending
  deductions, cash advances, and a full change history, all in one place
- Bulk editing of employees
- Archive (deactivate) employees without losing their historical records

## 3. Attendance & Timesheets

- **Import attendance** directly from Excel/CSV files or **Google Sheets** — no manual
  re-typing of biometric exports
- Automatically records clock-in / clock-out, total hours worked, breaks, and overtime
- **Overnight shift handling** — shifts that cross midnight are calculated correctly
- Detects late arrivals and flags abnormal attendance situations
- Tracks night-shift hours, holiday hours, and rest-day hours separately
- Detailed per-record view showing exactly how each shift was broken into pay segments

## 4. Payroll Computation

The heart of the system. Pay is computed precisely from each employee's actual attendance:

- **Regular hours** at the base rate
- **Overtime** (with a configurable grace period before OT counts)
- **Night differential** — a flat 10% of the base hourly rate for each hour worked
  between 10 PM and 6 AM, added on top of whatever that hour already earns
- **Holiday pay** — both regular and special non-working holidays
- **Rest-day pay**
- **Combined conditions** — the system correctly stacks rates when conditions overlap,
  e.g. overtime worked on a holiday that is also the employee's rest day
- **Rest days and holidays are paid without a shift window** — no shift is scheduled
  on those days, so work is paid from the actual clock-in and overtime begins after
  8 paid hours rather than at the (irrelevant) shift end
- **Late / undertime deductions** computed directly from attendance logs
- **Attendance gaps are flagged, never guessed** — a time record missing a clock-in or
  clock-out is marked *Incomplete* and skipped by payroll entirely, and the generation
  message reports how many were left out
- **Historically accurate**: each time record freezes the schedule it was measured
  against, so changing a shift never re-prices days already worked
- Each pay component is itemized and traceable, so every peso on the payslip can be explained

**Government (statutory) deductions — fully automatic:**
- SSS, PhilHealth (PHIC), and Pag-IBIG (HDMF) computed from official contribution tables
- SSS contributions use the correct salary base automatically

**Other deductions — all tracked as itemized line items:**
- Reusable deduction templates (loans, uniforms, etc.) that can be assigned to employees
- Goods deductions (rice, materials, groceries)
- **One-off pending deductions** (penalty, loan, cash advance): added to an employee,
  automatically applied on the next payroll, then marked resolved
- **Installment-based cash advances**: record a principal and per-period amount; the system
  automatically deducts one installment each payroll run, tracks the running balance, and
  marks the advance fully paid when the balance reaches zero

**Net pay** is calculated automatically: gross pay − all deductions.

## 5. Payslips & Reports

- Generate individual payslips for any employee and pay period
- **Print-ready PDF payslips** and **Excel payslips** using company-specific templates
- **Bulk printing** — produce payslips for an entire batch at once
- **Payroll summary export** to Excel — **automatically separated into one tab per company**
- **Attendance calendar** — a per-employee monthly calendar with each day color-coded
  (present, absent, holiday, rest day), showing clock in/out, late minutes, and overtime,
  plus monthly totals; filterable by company, employee, and month
- **13th-month pay report** — computed per Philippine standard (total basic pay ÷ 12),
  with year and company filters and totals

## 6. Multi-Company Support

- Manage payroll for multiple companies within a single system
- **Company records** with payroll cutoff, bank, and HR contact details
- Filter employees, payrolls, dashboard, and reports by company
- Each company's records stay separate while being managed in one place
- Company-specific payslip templates and logos

## 7. Flexible Payroll Cycles

- Run payroll for any date range — weekly, bi-weekly, semi-monthly, or custom cutoffs
- Supports non-standard cycles (e.g. every few days) to match real operations
- **Safe re-generation** — a payroll period can be re-run without creating duplicates or
  double-charging installments
- Draft → Processed workflow so payroll can be reviewed before it's finalized

## 8. Security & Access Control

- **Secure sign-in** required for the entire system (no anonymous access)
- **Role-based access** with three roles:
  - **Admin** — full access, including user management and system configuration
  - **HR** — day-to-day operations (employees, attendance, payroll, deductions, reports)
  - **Viewer** — read-only access
- Each screen only shows the actions a user is allowed to perform
- Admin-managed user accounts (create users, assign roles, reset passwords)

## 9. Audit Trail

- **Every change is tracked** — who made it, what changed, and when — across employees,
  payroll, deductions, and attendance records
- **Per-record change history** shown on each record
- **System-wide audit log** (admin) with filters by record type and action
- Provides accountability and supports compliance reviews

## 10. Help & Usability

- **Built-in user manual** accessible from within the app
- **Consistent, modern interface** across every screen
- Clear status indicators, summaries, and helpful empty states throughout

---

## Technology

- **Backend:** Ruby on Rails
- **Database:** PostgreSQL
- **Interface:** Clean, responsive web interface accessible from any browser
- **Deployment:** Runs on the client's own server via Docker

---

## Benefits to the Client

- **Eliminates manual computation errors** — pay is derived directly from attendance data
- **Saves time** — government deductions, installments, and payslips are generated automatically
- **Transparent & auditable** — every pay component and deduction is itemized, every change tracked
- **Secure** — role-based access ensures staff only see and do what they should
- **Scalable** — handles additional employees and companies without redesign
- **Single source of truth** — employees, attendance, payroll, deductions, and benefits in one place

---

## Optional Future Enhancements

Available to prioritize in later phases based on the client's needs:

- Leave & vacation management
- Direct biometric device integration (e.g. NGTECO)
- Attendance correction workflow for missed punches
- Recruitment and performance modules
- Audit-trail rollback (restore a record to a previous version)

---

*This document describes the system's current capabilities as built. Optional future
enhancements will be confirmed during planning.*
