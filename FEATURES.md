# Payroll & HR System — Feature Overview

A custom-built Payroll & HR solution that simplifies employee management, attendance
tracking, and payroll computation. Built for accuracy, transparency, and multi-company
operations.

---

## At a Glance

- ✅ Automatic payroll computation — gross pay, overtime, night differential, holidays, rest days
- ✅ Handles overlapping pay conditions (e.g. *holiday + overtime + rest day* in one shift)
- ✅ Automatic government deductions (SSS, PhilHealth, Pag-IBIG)
- ✅ Manual deductions (loans, cash advances, goods, penalties)
- ✅ Attendance import from spreadsheets and Google Sheets
- ✅ Professional payslips — printable PDF and Excel
- ✅ Multi-company support in one system
- ✅ Flexible pay cycles (weekly, bi-weekly, or custom — even every few days)

---

## 1. Employee Management

- Store complete employee profiles — name, ID, company, pay rate, daily allowance,
  employment status, and payment method (Cash or Landbank ATM)
- Define each employee's work schedule: shift times, break times, work days, and rest days
- Reusable **shift templates** so common schedules can be applied across many employees
- **Per-employee payroll history** — view every payslip a worker has received, with running
  lifetime net-pay totals, from their profile page
- Bulk editing of employees
- Archive (deactivate) employees without losing their historical records

## 2. Attendance & Timesheets

- **Import attendance** directly from Excel/CSV files or **Google Sheets** — no manual
  re-typing of biometric exports
- Automatically records clock-in / clock-out, total hours worked, breaks, and overtime
- **Overnight shift handling** — shifts that cross midnight are calculated correctly
- Detects late arrivals and flags abnormal attendance situations
- Tracks night-shift hours, holiday hours, and rest-day hours separately

## 3. Payroll Computation

The heart of the system. Pay is computed precisely from each employee's actual attendance:

- **Regular hours** at the base rate
- **Overtime** (with a configurable grace period before OT counts)
- **Night differential** for hours worked late at night
- **Holiday pay** — both regular and special non-working holidays
- **Rest-day pay**
- **Combined conditions** — the system correctly stacks rates when conditions overlap,
  e.g. overtime worked on a holiday that is also the employee's rest day
- **Late / undertime deductions** computed directly from attendance logs
- Each pay component is itemized and traceable, so every peso on the payslip can be explained

**Government (statutory) deductions — fully automatic:**
- SSS, PhilHealth (PHIC), and Pag-IBIG (HDMF) computed from official contribution tables
- SSS contributions use the correct salary base automatically

**Other deductions:**
- Cash advances, loans (SSS / Pag-IBIG), rice, groceries, materials, and custom deductions
- Reusable deduction templates that can be assigned to employees

**Net pay** is calculated automatically: gross pay − all deductions.

## 4. Payslips & Reports

- Generate individual payslips for any employee and pay period
- **Print-ready PDF payslips** and **Excel payslips** using company-specific templates
- **Bulk printing** — produce payslips for an entire batch at once
- **Payroll summary reports** exported to Excel
- **Attendance reports** — absences, late counts, total hours, and overtime per employee,
  filterable by company and date range

## 5. Multi-Company Support

- Manage payroll for multiple companies within a single system
- Filter employees, payrolls, and reports by company
- Each company's records stay separate while being managed in one place

## 6. Flexible Payroll Cycles

- Run payroll for any date range — weekly, bi-weekly, semi-monthly, or custom cutoffs
- Supports non-standard cycles (e.g. every few days) to match real operations
- **Safe re-generation** — a payroll period can be re-run without creating duplicates
- Draft → Processed workflow so payroll can be reviewed before it's finalized

---

## Technology

- **Backend:** Ruby on Rails
- **Database:** PostgreSQL
- **Interface:** Clean web interface for HR/admin use, accessible from any browser
- **Deployment:** Runs on the client's own server via Docker

---

## Benefits to the Client

- **Eliminates manual computation errors** — pay is derived directly from attendance data
- **Saves time** — government deductions and payslips are generated automatically
- **Transparent & auditable** — every pay component and deduction is itemized
- **Scalable** — handles additional employees and companies without redesign
- **Single source of truth** — employees, attendance, payroll, and deductions in one place

---

## Planned Enhancements (Future Phases)

These are on the roadmap and can be prioritized based on the client's needs:

- User accounts with role-based access (admin / HR / viewer)
- Audit trail / change history (who changed what, and when)
- Installment-based cash advances (repaid automatically over several pay periods)
- Deduction approval workflow (pending → resolved)
- 13th-month pay computation
- Leave & vacation management
- Direct biometric device integration (e.g. NGTECO)
- Attendance correction workflow for missed punches

---

*This document describes the system's current capabilities. Feature availability for future
phases will be confirmed during planning.*
