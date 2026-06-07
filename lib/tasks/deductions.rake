# Deductions unification — Phase 2 backfill (see DEDUCTIONS_MIGRATION.md).
#
#   bin/rails deductions:tag_masters   # tag master Deductions with category_kind/statutory_kind
#   bin/rails deductions:backfill      # materialize hardcoded columns as PayrollDeduction line items
#   bin/rails deductions:reconcile     # verify SUM(line items) == total_deductions for every payroll
#
# backfill is idempotent and runs inside a transaction with the reconciliation
# gate at the end — any mismatch rolls the whole thing back.

namespace :deductions do
  # Maps each hardcoded payroll column to its target line-item category/label.
  COLUMN_MAP = {
    sss_amount:          { category: :statutory,      label: "SSS",          statutory_kind: :sss },
    phic_amount:         { category: :statutory,      label: "PHIC",         statutory_kind: :phic },
    hdmf_amount:         { category: :statutory,      label: "HDMF",         statutory_kind: :hdmf },
    sss_loan:            { category: :government_loan, label: "SSS Loan" },
    hdmf_loan:           { category: :government_loan, label: "HDMF Loan" },
    cash_advance:        { category: :cash_advance,    label: "Cash Advance" },
    rice_deduction:      { category: :goods,           label: "Rice" },
    materials_deduction: { category: :goods,           label: "Materials" },
    groceries_deduction: { category: :goods,           label: "Groceries" },
    late_ut_amount:      { category: :adjustment,      label: "Late / UT" },
    overpayment:         { category: :adjustment,      label: "Overpayment" }
  }.freeze

  BACKFILLED_CATEGORIES = %i[statutory government_loan cash_advance goods adjustment].freeze

  desc "Tag master Deductions with category_kind and statutory_kind"
  task tag_masters: :environment do
    rules = [
      { kind: :statutory,      stat: :sss,  match: ->(n) { n =~ /\Asss\z/i } },
      { kind: :statutory,      stat: :phic, match: ->(n) { n =~ /\Aphic\z/i || n =~ /philhealth/i } },
      { kind: :statutory,      stat: :hdmf, match: ->(n) { (n =~ /hdmf/i || n =~ /pag.?ibig/i) && n !~ /loan/i } },
      { kind: :government_loan, stat: :none, match: ->(n) { n =~ /sss.*loan/i } },
      { kind: :government_loan, stat: :none, match: ->(n) { n =~ /(hdmf|pag.?ibig).*loan/i } },
      { kind: :goods,           stat: :none, match: ->(n) { n =~ /rice|grocer|material/i } }
    ]

    Deduction.find_each do |d|
      rule = rules.find { |r| r[:match].call(d.name.to_s) }
      next unless rule

      d.update_columns(
        category_kind: Deduction.category_kinds[rule[:kind].to_s],
        statutory_kind: Deduction.statutory_kinds[rule[:stat].to_s]
      )
      puts "  tagged ##{d.id} #{d.name.inspect} -> #{rule[:kind]}/#{rule[:stat]}"
    end
    puts "tag_masters done."
  end

  desc "Backfill hardcoded payroll columns into PayrollDeduction line items (idempotent)"
  task backfill: :environment do
    Rake::Task["deductions:tag_masters"].invoke

    statutory_masters = {
      sss:  Deduction.statutory_sss.first,
      phic: Deduction.statutory_phic.first,
      hdmf: Deduction.statutory_hdmf.first
    }

    created = 0
    tagged_standard = 0

    ActiveRecord::Base.transaction do
      Payroll.find_each do |p|
        # --- Idempotency ---
        # Remove rows previously created by this task (by category)...
        p.payroll_deductions.where(category: BACKFILLED_CATEGORIES).delete_all
        # ...and the legacy display-only "Statutory" duplicates (category still nil).
        p.payroll_deductions.where(note: "Statutory", category: nil).delete_all

        # --- Tag the remaining rows (standard + manual) as :standard ---
        p.payroll_deductions.where(category: nil).find_each do |pd|
          pd.update_columns(
            category: PayrollDeduction.categories["standard"],
            label: (pd.label.presence || pd.deduction&.name || pd.note.presence || "Deduction")
          )
          tagged_standard += 1
        end

        # --- Create line items from each non-zero column ---
        pos = 100
        COLUMN_MAP.each do |col, meta|
          amount = p[col].to_f
          next if amount.zero?

          master = meta[:statutory_kind] ? statutory_masters[meta[:statutory_kind]] : nil
          p.payroll_deductions.create!(
            deduction: master,
            amount: amount,
            category: meta[:category],
            label: meta[:label],
            note: meta[:label],
            position: (pos += 1)
          )
          created += 1
        end
      end

      puts "Created #{created} line items; tagged #{tagged_standard} existing rows as :standard."

      # --- Reconciliation gate ---
      mismatches = reconcile_payrolls
      if mismatches.any?
        mismatches.first(20).each do |m|
          puts "  MISMATCH ##{m[:id]}: line_items=#{m[:recomputed]} stored=#{m[:stored]} diff=#{m[:diff]}"
        end
        raise ActiveRecord::Rollback, "Reconciliation failed for #{mismatches.size} payroll(s) — rolled back."
      end

      puts "Reconciliation passed for all #{Payroll.count} payrolls. ✅"
    end

    # raise(ActiveRecord::Rollback) is swallowed by the transaction; re-check to set exit status.
    if reconcile_payrolls.any?
      abort "Backfill ROLLED BACK due to reconciliation mismatch. No changes were committed."
    end
  end

  desc "Verify SUM(line items) == total_deductions for every payroll"
  task reconcile: :environment do
    mismatches = reconcile_payrolls
    if mismatches.empty?
      puts "All #{Payroll.count} payrolls reconcile. ✅"
    else
      mismatches.each do |m|
        puts "MISMATCH ##{m[:id]}: line_items=#{m[:recomputed]} stored=#{m[:stored]} diff=#{m[:diff]}"
      end
      abort "#{mismatches.size} payroll(s) failed reconciliation."
    end
  end

  # Returns an array of mismatch hashes (empty if all good).
  def reconcile_payrolls
    Payroll.find_each.filter_map do |p|
      recomputed = p.payroll_deductions.sum(:amount).to_f.round(2)
      stored = p.total_deductions.to_f.round(2)
      diff = (recomputed - stored).abs.round(2)
      next if diff <= 0.01

      { id: p.id, recomputed: recomputed, stored: stored, diff: diff }
    end
  end
end
