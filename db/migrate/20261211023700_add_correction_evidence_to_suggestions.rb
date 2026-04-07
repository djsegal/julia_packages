class AddCorrectionEvidenceToSuggestions < ActiveRecord::Migration[8.1]
  def change
    add_column :suggestions, :correction_evidence, :jsonb
    add_index :suggestions,
              "((correction_evidence->>'uuid')), category_slug, COALESCE(sub_category_slug, '')",
              unique: true, where: "correction_evidence IS NOT NULL", name: "index_suggestions_on_correction_identity"
  end
end
