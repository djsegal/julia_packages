class StoreEvidenceExcerptVector < ActiveRecord::Migration[8.1]
  # Search ranks and rechecks thousands of passages per prose query; storing the vector
  # avoids recomputing to_tsvector for every candidate row.
  def change
    add_column :evidence_passages, :excerpt_vector, :virtual, type: :tsvector,
      as: "to_tsvector('english'::regconfig, excerpt)", stored: true
    add_index :evidence_passages, :excerpt_vector, using: :gin, name: "index_evidence_passages_on_excerpt_vector"
    remove_index :evidence_passages, "to_tsvector('english'::regconfig, excerpt)", using: :gin,
      name: "index_evidence_passages_on_excerpt"
  end
end
