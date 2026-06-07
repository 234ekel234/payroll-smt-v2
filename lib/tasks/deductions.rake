# Deductions unification — Phase 2 backfill (see DEDUCTIONS_MIGRATION.md).
#
#   bin/rails deductions:tag_masters   # tag master Deductions with category_kind/statutory_kind
#   bin/rails deductions:backfill      # materialize hardcoded columns as PayrollDeduction line items
#   bin/rails deductions:reconcile     # verify SUM(line items) == total_deductions for every payroll
#
# backfill is idempotent and runs inside a transaction with the reconciliation
# gate at the end — any mismatch rolls the whole thing back.

namespace :deductions do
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

    ActiveRecord::Base.transaction do
      Payroll.find_each do |p|
        # Remove legacy display-only "Statutory" duplicates from before Phase 1.
        p.payroll_deductions.where(note: "Statutory", category: nil).delete_all
        # Materialize columns into line items via the canonical model logic.
        # NOTE: this intentionally does NOT touch total_deductions, so the gate
        # below can still compare the new line-item sum against the prior total.
        p.rebuild_deduction_line_items!
      end

      puts "Rebuilt line items for #{Payroll.count} payrolls."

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
