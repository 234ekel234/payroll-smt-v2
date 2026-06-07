class AddCategoryKindAndStatutoryKindToDeductions < ActiveRecord::Migration[8.1]
  def change
    # Phase 1 (Expand): additive only.
    # `category_kind` is a NEW integer enum column (the existing string `category`
    # column is left untouched to avoid clobbering current data). Defaults to
    # `standard` (5) since all existing master deductions are manual/standard.
    add_column :deductions, :category_kind, :integer, default: 5, null: false

    # Identifies which statutory contribution a master deduction represents,
    # replacing the fragile `name ILIKE "%SSS%"` lookup in Phase 3. 0 = none.
    add_column :deductions, :statutory_kind, :integer, default: 0, null: false
  end
end
