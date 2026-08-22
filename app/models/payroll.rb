class Payroll < ApplicationRecord
  # Audit trail (who changed what, when). Note: calculate_final_amounts! writes
  # derived totals via update_columns, which intentionally bypasses versioning;
  # versions capture the user-entered changes (gross_pay, status, dates, etc.).
  has_paper_trail

  belongs_to :employee
  has_many :payroll_deductions, dependent: :destroy
  has_many :deductions, through: :payroll_deductions
  # When a payroll is deleted, clear the FK on pending_deductions so PG doesn't block.
  # The pending_deduction itself is kept for audit; it's reset to pending so it
  # can be re-applied if the payroll is regenerated.
  has_many :applied_pending_deductions,
           class_name: "PendingDeduction",
           foreign_key: :payroll_id,
           dependent: :nullify

  # Cash-advance installments collected on this payroll. On destroy we refund each
  # installment to the advance's balance (see refund_cash_advance_installments)
  # rather than silently dropping it, then clear the ledger rows so the FK to
  # payrolls doesn't block the delete.
  has_many :cash_advance_payments, dependent: :destroy

  before_destroy :reset_pending_deductions
  before_destroy :refund_cash_advance_installments, prepend: true

  has_many :daily_time_records, ->(payroll) {
    where(date: payroll.start_date..payroll.end_date)
  }, through: :employee

  validates :start_date, :end_date, :gross_pay, presence: true

  accepts_nested_attributes_for :payroll_deductions, allow_destroy: true, reject_if: :all_blank

  # --- PUBLIC HELPERS ---

  # --- DEDUCTION READS (Phase 4: sourced from line items, not columns) ---

  # Non-zero deduction line items in display order — drives dynamic payslip
  # rendering. Reimbursements are additions (not deductions) and are surfaced
  # separately via reimbursement_line_items.
  def deduction_line_items
    payroll_deductions.reject { |pd| pd.amount.to_f.zero? || pd.reimbursement? }
                      .sort_by { |pd| [ pd.position.to_i, pd.id.to_i ] }
  end

  # Non-zero reimbursement line items (additions to pay), in display order.
  def reimbursement_line_items
    payroll_deductions.select { |pd| pd.reimbursement? && pd.amount.to_f.nonzero? }
                      .sort_by { |pd| [ pd.position.to_i, pd.id.to_i ] }
  end

  # Total reimbursements (additions) applied to this payroll.
  def total_reimbursements
    deductions_in(:reimbursement)
  end

  # Sum of line items across the given categories (symbols).
  def deductions_in(*categories)
    cats = categories.map(&:to_s)
    payroll_deductions.select { |pd| cats.include?(pd.category) }.sum { |pd| pd.amount.to_f }
  end

  # Sum of line item(s) carrying a given label — mirrors the legacy columns.
  def deduction_amount(label)
    payroll_deductions.select { |pd| pd.label == label }.sum { |pd| pd.amount.to_f }
  end

  def total_statutory
    deductions_in(:statutory)
  end

  # Phase 5: the hardcoded columns are gone. These read from line items by label;
  # writes happen via apply_amount_fields / apply_statutory_deductions.
  def sss_amount;          deduction_amount("SSS");          end
  def phic_amount;         deduction_amount("PHIC");         end
  def hdmf_amount;         deduction_amount("HDMF");         end
  def sss_loan;            deduction_amount("SSS Loan");     end
  def hdmf_loan;           deduction_amount("HDMF Loan");    end
  def cash_advance;        deduction_amount("Cash Advance"); end
  def rice_deduction;      deduction_amount("Rice");         end
  def materials_deduction; deduction_amount("Materials");    end
  def groceries_deduction; deduction_amount("Groceries");    end
  def late_ut_amount;      deduction_amount("Late / UT");    end
  def overpayment;         deduction_amount("Overpayment");  end

  # --- TARDINESS ---
  # Minute counts behind the "Late / UT" line. The generator adds their peso value
  # back into basic_pay and deducts the same amount, so these are the attendance
  # explanation for that line, not a second deduction. Counted on ordinary scheduled
  # work days only (see TimeSlicerService#scheduled_work_day?).

  # Total late minutes across the period's daily time records.
  def late_minutes_total
    daily_time_records.sum(:late_minutes)
  end

  # Total undertime (early-out) minutes across the period's daily time records.
  def undertime_minutes_total
    daily_time_records.sum(:undertime_minutes)
  end

  # Minutes waived by the late grace: restored into basic_pay but never deducted.
  def late_forgiven_minutes_total
    daily_time_records.sum(:late_forgiven_minutes)
  end

  # Late + undertime, i.e. every scheduled minute not worked. Restored into
  # basic_pay in full; the grace-forgiven share is excluded from the deduction.
  def tardy_minutes_total
    late_minutes_total + undertime_minutes_total
  end

  # The portion actually charged as the "Late / UT" line.
  def deducted_tardy_minutes_total
    tardy_minutes_total - late_forgiven_minutes_total
  end

  # Peso value of the tardiness, on the same per-day basis as pay generation: the
  # daily rate over the period's scheduled paid hours, not a fixed eight. Pass a
  # precomputed minute count to avoid a second query when the caller already has it.
  def late_pay_equivalent(minutes = tardy_minutes_total)
    (minutes.to_i * per_minute_rate).round(2)
  end

  # The daily rate spread over one scheduled paid minute. Averaged across the
  # period's days, which is exact whenever they share a schedule (the normal case)
  # and a fair blend when a period straddles a schedule change. The generator
  # itself values each day separately — this is the payslip's summary figure.
  def per_minute_rate
    bases = daily_time_records.complete.map(&:paid_minutes_basis)
    basis = bases.any? ? bases.sum.to_f / bases.size : DailyTimeRecord::DEFAULT_PAID_MINUTES
    daily_rate.to_f / basis
  end

  # --- CORE LOGIC ---

  def apply_all_deductions(sss: false, ph: false, pi: false, late_ut: 0)
    transaction do
      # 1. Clear existing snapshots to ensure a fresh calculation (Prevents doubling on re-run)
      self.payroll_deductions.destroy_all

      # 2. Apply the employee's standing (recurring) deductions automatically
      apply_recurring_deductions

      # 3. Apply Statutory Deductions (SSS, PhilHealth, Pag-IBIG)
      apply_statutory_deductions(sss, ph, pi)

      # 4. Apply this employee's pending one-off deductions, marking them resolved
      apply_pending_deductions

      # 5. Deduct the lateness the generator added back into basic_pay (net-neutral)
      apply_late_ut_deduction(late_ut)

      # 6. Apply installment cash advances (decrement balance once per payroll)
      apply_cash_advances

      # 7. Final Tally & Save
      calculate_final_amounts!
    end
  end

  # Deducts the lateness the generator added back into basic_pay, as an explicit
  # "Late / UT" adjustment line. Net-neutral (gross was inflated by the same
  # amount), but the tardiness now appears as an itemized deduction and statutory
  # bases sit on the full salary. Runs before cash advances so the installment cap
  # (available pay) accounts for the late deduction. Category :adjustment with the
  # "Late / UT" label so an edit-save rebuilds it from the Late/UT form field
  # (COLUMN_MAP), exactly like Cash Advance survives via the Cash Advance field.
  def apply_late_ut_deduction(amount)
    amount = amount.to_f.round(2)
    return if amount <= 0

    payroll_deductions.create!(
      amount: amount,
      category: :adjustment,
      label: "Late / UT",
      note: "Tardiness",
      position: DeductionCategories::LABEL_POSITIONS.fetch("Late / UT", 100)
    )
  end

  # Deducts one installment per active cash advance and records it in the payment
  # ledger. Idempotent across re-generation: if a payment already exists for THIS
  # payroll, the same amount is re-applied without touching the balance again.
  def apply_cash_advances
    employee.cash_advances.find_each do |ca|
      existing = ca.payments.find_by(payroll_id: id)

      if existing
        amount = existing.amount.to_f
      else
        next unless ca.active? && ca.balance.to_f > 0
        next if ca.paused?

        # Skip-once: consume the flag and record the period so re-generating THIS
        # payroll also skips, while later periods resume automatically.
        if ca.skip_next?
          ca.update!(skip_next: false, skipped_until: end_date)
          next
        end
        next if ca.skipped_until && end_date <= ca.skipped_until

        amount = ca.next_installment
        next if amount <= 0

        # Cap at available pay so an installment never collects more than the
        # employee's take-home. net_pay floors at 0, so over-collecting would
        # record a repayment that was never actually withheld. Reimbursements are
        # refunds (not earnings), so they don't fund repayment; already-applied
        # deductions — including cash advances collected earlier in this loop —
        # reduce what's available.
        available = [ gross_pay.to_f - deductions_applied_so_far, 0 ].max
        amount = [ amount, available ].min.round(2)
        next if amount <= 0

        ca.payments.create!(payroll: self, amount: amount)
        ca.update!(balance: (ca.balance.to_f - amount).round(2))
        ca.paid_off! if ca.balance.to_f <= 0
      end

      next if amount <= 0

      # Categorised as a cash advance (not a misc/standard line) with the exact
      # "Cash Advance" label so it groups under Company Specifics → Cash Advance and
      # survives an edit-save (apply_amount_fields rebuilds this category from the
      # Cash Advance field). The advance description, if any, is kept in the note.
      payroll_deductions.create!(
        amount: amount,
        category: :cash_advance,
        label: "Cash Advance",
        note: [ "Cash Advance Installment", ca.description.presence ].compact.join(": "),
        position: DeductionCategories::LABEL_POSITIONS.fetch("Cash Advance", 100)
      )
    end
  end

  # Sum of deduction line items already applied (excludes reimbursements, which
  # are additions). Recomputed each call so cash advances collected earlier in
  # apply_cash_advances count against what's still available.
  def deductions_applied_so_far
    reimbursement_cat = PayrollDeduction.categories[:reimbursement]
    payroll_deductions.where.not(category: reimbursement_cat).sum(:amount).to_f
  end

  # Applies the employee's pending one-off deductions to this payroll as line
  # items and marks them `applied`. Idempotent across re-generation: ones already
  # applied to THIS payroll are re-created (destroy_all wiped them) and re-marked.
  def apply_pending_deductions
    PendingDeduction.for_payroll_application(self).where(employee_id: employee_id).find_each do |pd|
      is_reimbursement = pd.reimbursement?
      payroll_deductions.create!(
        amount: pd.amount,
        category: is_reimbursement ? :reimbursement : :standard,
        label: pd.description,
        note: is_reimbursement ? "Reimbursement" : "Pending Deduction"
      )
      pd.update!(status: :applied, payroll: self)
    end
  end

  # Persists the form's amount fields (sss_amount, cash_advance, …) as line items.
  # Accepts a hash keyed by the legacy column name (string or symbol). Idempotent:
  # all amount-field categories are rebuilt from the supplied values each call.
  # Ad-hoc nested rows (category :standard) are left untouched.
  #
  # This is the *edit* path (manual entry/override). The *generation* path sets
  # statutory amounts via apply_statutory_deductions instead; the two never run
  # together, so statutory is never double-written.
  def apply_amount_fields(fields)
    fields = fields.to_h.transform_keys(&:to_s)

    # Rebuild only what this form can actually recreate: a line item is cleared
    # when its category is column-backed AND its label is one the submitted fields
    # will rewrite. Clearing the whole category deleted every line item in it,
    # including ones no field maps to — a recurring "Pag Ibig Loan"
    # (government_loan) or "Rice Allowance" (goods) has no matching amount field,
    # so an edit-save wiped it with nothing left to restore it and the deduction
    # silently vanished from the payslip. Scoping to the submitted columns also
    # means a partial form only touches the fields it actually sent.
    submitted = DeductionCategories::COLUMN_MAP.select { |column, _| fields.key?(column.to_s) }

    payroll_deductions
      .where(category: DeductionCategories::COLUMN_BACKED_CATEGORIES)
      .where(label: submitted.values.map { |meta| meta[:label] })
      .delete_all

    submitted.each do |column, meta|
      amount = fields[column.to_s].to_f
      next if amount.zero?

      build_deduction_line_item(meta[:label], meta[:category], amount, statutory_kind: meta[:statutory_kind])
    end
  end

  # Reconciles the cash-advance ledger with an edited "Cash Advance" total.
  #
  # Generation collects installments through apply_cash_advances, which decrements
  # each advance's balance and records a CashAdvancePayment. The edit path only
  # rewrote the line item, so changing the figure on the payslip left the balance
  # decremented by the ORIGINAL installment: the ledger and the payslip drifted
  # apart permanently, and destroying the payroll then refunded the ledger amount
  # rather than what was actually withheld.
  #
  # The difference is absorbed by this payroll's payments in order, bounded on both
  # sides — a payment can never drop below zero, and an increase can never collect
  # more than the advance still owes. A raise beyond every advance's outstanding
  # balance is left on the line item as the manual override the operator typed, but
  # is not booked against an advance; there is no advance left to book it to.
  def sync_cash_advance_ledger!
    payments = cash_advance_payments.includes(:cash_advance).order(:id).to_a
    return if payments.empty?

    # Read the total back from the database: apply_amount_fields writes through the
    # association, so the in-memory copy the edit was loaded with is stale.
    new_total = payroll_deductions.where(category: :cash_advance, label: "Cash Advance").sum(:amount).to_f
    delta = (new_total - payments.sum { |p| p.amount.to_f }).round(2)
    return if delta.zero?

    transaction do
      payments.each do |payment|
        break if delta.zero?
        advance = payment.cash_advance
        next unless advance

        applied = if delta.negative?
          # Refunding: give back at most what this payment collected.
          [ delta, -payment.amount.to_f ].max
        else
          # Collecting more: never beyond what the advance still owes.
          [ delta, advance.balance.to_f ].min
        end.round(2)
        next if applied.zero?

        advance.balance = (advance.balance.to_f - applied).round(2)
        # A cancelled advance stays cancelled — it was written off, and a balance
        # movement is not a reason to revive it.
        advance.status = (advance.balance.to_f <= 0 ? :paid_off : :active) unless advance.cancelled?
        advance.save!

        new_amount = (payment.amount.to_f + applied).round(2)
        # CashAdvancePayment requires a positive amount, so a fully-refunded
        # installment is removed rather than stored as a zero row.
        new_amount.zero? ? payment.destroy! : payment.update!(amount: new_amount)

        delta = (delta - applied).round(2)
      end
    end
  end

  # Rebuilds reimbursement line items (additions to pay) from the edit form.
  # Idempotent, mirroring apply_amount_fields: clears existing reimbursements and
  # recreates them from the supplied rows. Each row is { description:, amount: }.
  def apply_reimbursements(rows)
    payroll_deductions.where(category: :reimbursement).delete_all

    Array(rows).each do |row|
      description = row[:description].to_s.strip
      amount      = row[:amount].to_f
      next if description.blank? || amount <= 0

      payroll_deductions.create!(
        category: :reimbursement,
        label: description,
        amount: amount,
        note: "Reimbursement"
      )
    end
  end

  # Sum of all line items is the single source of truth for the total.
  def calculate_final_amounts!
    tag_untagged_as_standard!

    lines = payroll_deductions.reload
    reimbursement_cat = PayrollDeduction.categories[:reimbursement]
    deductions_total    = lines.where.not(category: reimbursement_cat).sum(:amount).round(2)
    reimbursements_total = lines.where(category: reimbursement_cat).sum(:amount).round(2)

    # Reimbursements are added AFTER the zero-floor so a refund is always paid,
    # even when deductions have zeroed out the salary.
    net = ([ (gross_pay.to_f - deductions_total), 0 ].max + reimbursements_total).round(2)

    update_columns(
      total_deductions: deductions_total,
      net_pay: net
    )
  end

  private

  # Resets applied pending_deductions back to pending before the payroll is
  # destroyed, so they can be re-applied if the period is regenerated.
  # dependent: :nullify on the association clears payroll_id; this handles status.
  def reset_pending_deductions
    applied_pending_deductions.update_all(status: PendingDeduction.statuses[:pending])
  end

  # Before the payroll (and its cash_advance_payments) are destroyed, add each
  # collected installment back to its cash advance's balance and re-open any that
  # had been fully paid off. This keeps balances correct on deletion and makes
  # re-generation a wash (refund on delete, re-collect on recreate).
  def refund_cash_advance_installments
    cash_advance_payments.includes(:cash_advance).each do |payment|
      advance = payment.cash_advance
      next unless advance

      advance.balance = (advance.balance.to_f + payment.amount.to_f).round(2)
      advance.status = :active if advance.paid_off?
      advance.save!
    end
  end

  # Creates one categorized line item, linking the statutory master when relevant.
  def build_deduction_line_item(label, category, amount, statutory_kind: nil)
    master = statutory_kind ? Deduction.where(statutory_kind: statutory_kind).first : nil
    payroll_deductions.create!(
      deduction: master,
      amount: amount.to_f,
      category: category,
      label: label,
      note: label,
      position: DeductionCategories::LABEL_POSITIONS.fetch(label, 100)
    )
  end

  # Ad-hoc rows added via the form's nested attributes arrive without a category.
  def tag_untagged_as_standard!
    payroll_deductions.where(category: nil).find_each do |pd|
      pd.update_columns(
        category: PayrollDeduction.categories["standard"],
        label: (pd.label.presence || pd.deduction&.name || pd.note.presence || "Deduction")
      )
    end
  end

  # Applies each of the employee's active standing deductions as a line item,
  # using the per-employee override amount (or the catalog amount / % of gross).
  def apply_recurring_deductions
    employee.employee_deductions.active.includes(:deduction).each do |ed|
      d = ed.deduction
      amount = ed.amount_for(gross_pay).round(2)
      next if amount <= 0

      payroll_deductions.create!(
        deduction: d,
        amount: amount,
        category: d.category_kind.presence || :standard,
        label: d.name,
        note: "Recurring Deduction"
      )
    end
  end

  # Computes statutory contributions and writes them directly as line items
  # (the statutory master is linked by statutory_kind).
  def apply_statutory_deductions(sss, ph, pi)
    results = PayrollCalculator.calculate_all(
      self.employee,
      self.start_date,
      apply_sss: sss,
      apply_ph:  ph,
      apply_pi:  pi
    )

    payroll_deductions.where(category: :statutory).delete_all

    {
      sss:  [ sss, results[:sss_ee],        "SSS" ],
      phic: [ ph,  results[:philhealth_ee], "PHIC" ],
      hdmf: [ pi,  results[:pagibig_ee],    "HDMF" ]
    }.each do |kind, (apply, amount, label)|
      next unless apply && amount.to_f > 0

      build_deduction_line_item(label, :statutory, amount, statutory_kind: kind)
    end
  end
end
