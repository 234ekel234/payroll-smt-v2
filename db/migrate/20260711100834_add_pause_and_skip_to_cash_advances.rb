class AddPauseAndSkipToCashAdvances < ActiveRecord::Migration[8.1]
  def change
    # Indefinite pause: no installments collected until resumed.
    add_column :cash_advances, :paused, :boolean, default: false, null: false
    # Skip-once: intent to skip the next collection.
    add_column :cash_advances, :skip_next, :boolean, default: false, null: false
    # Records the period that was skipped so re-generating it also skips (and
    # later periods resume automatically).
    add_column :cash_advances, :skipped_until, :date
  end
end
