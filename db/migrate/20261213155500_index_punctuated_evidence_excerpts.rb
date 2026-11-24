class IndexPunctuatedEvidenceExcerpts < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :evidence_passages, "lower(excerpt) gin_trgm_ops",
      name: "index_evidence_passages_on_punctuated_excerpt", using: :gin, algorithm: :concurrently,
      where: "strpos(excerpt, '@') > 0 OR strpos(excerpt, '!') > 0"
  end
end
