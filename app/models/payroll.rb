class Payroll < ApplicationRecord
  belongs_to :employee
  has_many :payroll_deductions, dependent: :destroy
  has_many :deductions, through: :payroll_deductions
  
  has_many :daily_time_records, ->(payroll) { 
    where(date: payroll.start_date..payroll.end_date) 
  }, through: :employee

  validates :start_date, :end_date, :gross_pay, presence: true

  accepts_nested_attributes_for :payroll_deductions, allow_destroy: true, reject_if: :all_blank

  # --- PUBLIC HELPERS ---

  def total_statutory
    sss_amount.to_f + phic_amount.to_f + hdmf_amount.to_f
  end

  # Safety Helpers for Excel and Calculations
  def sss_loan; self[:sss_loan].to_f; end
  def hdmf_loan; self[:hdmf_loan].to_f; end
  def cash_advance; self[:cash_advance].to_f; end
  def rice_deduction; self[:rice_deduction].to_f; end
  def materials_deduction; self[:materials_deduction].to_f; end
  def groceries_deduction; self[:groceries_deduction].to_f; end
  def late_ut_amount; self[:late_ut_amount].to_f; end
  def overpayment; self[:overpayment].to_f; end

  # --- CORE LOGIC ---

  def apply_all_deductions(standard_ids: [], custom_amounts: {}, sss: false, ph: false, pi: false)
    transaction do
      # 1. Clear existing snapshots to ensure a fresh calculation (Prevents doubling on re-run)
      self.payroll_deductions.destroy_all

      # 2. Apply Standard Master Deductions (Loans, Uniforms, etc.)
      apply_standard_deductions(standard_ids, custom_amounts)

      # 3. Apply Statutory Deductions (SSS, PhilHealth, Pag-IBIG)
      apply_statutory_deductions(sss, ph, pi)

      # 4. Final Tally & Save
      calculate_final_amounts!
    end
  end

  # Materializes the hardcoded columns into line items and tags any ad-hoc rows,
  # WITHOUT recomputing the stored total. Exposed so the backfill task can reuse
  # the exact same logic and still reconcile against the previous stored total.
  def rebuild_deduction_line_items!
    sync_column_deductions!
    tag_untagged_as_standard!
  end

  # Phase 3: line items are the single source of truth for the total. The legacy
  # columns are still written (in parallel) and mirrored into line items by
  # rebuild_deduction_line_items!, so SUM(line items) == total by construction.
  def calculate_final_amounts!
    rebuild_deduction_line_items!

    total = payroll_deductions.reload.sum(:amount).round(2)

    update_columns(
      total_deductions: total,
      net_pay: [(gross_pay.to_f - total), 0].max.round(2)
    )
  end

  private

  # Idempotently rebuild the column-backed line items from the hardcoded columns.
  def sync_column_deductions!
    payroll_deductions.where(category: DeductionCategories::COLUMN_BACKED_CATEGORIES).delete_all

    pos = 100
    DeductionCategories::COLUMN_MAP.each do |column, meta|
      amount = self[column].to_f
      next if amount.zero?

      master = meta[:statutory_kind] ? Deduction.where(statutory_kind: meta[:statutory_kind]).first : nil
      payroll_deductions.create!(
        deduction: master,
        amount: amount,
        category: meta[:category],
        label: meta[:label],
        note: meta[:label],
        position: (pos += 1)
      )
    end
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

  def apply_standard_deductions(selected_ids, custom_amounts = {})
    ids = Array(selected_ids).reject(&:blank?)
    return if ids.empty?

    Deduction.where(id: ids).each do |d|
      override = custom_amounts[d.id.to_s]
      amount = override.present? ? override.to_f : d.amount.to_f
      self.payroll_deductions.create!(
        deduction: d,
        amount: amount,
        category: :standard,
        label: d.name,
        note: "Standard Deduction"
      )
    end
  end

  # Computes statutory contributions and writes the legacy columns. The matching
  # line items are materialized from those columns by sync_column_deductions!
  # (looked up by statutory_kind, not by name).
  def apply_statutory_deductions(sss, ph, pi)
    results = PayrollCalculator.calculate_all(
      self.employee,
      self.start_date,
      apply_sss: sss,
      apply_ph:  ph,
      apply_pi:  pi
    )

    update_columns(
      sss_amount:  sss ? results[:sss_ee] : 0,
      phic_amount: ph  ? results[:philhealth_ee] : 0,
      hdmf_amount: pi  ? results[:pagibig_ee] : 0
    )
  end
end