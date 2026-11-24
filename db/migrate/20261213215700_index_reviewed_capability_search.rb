class IndexReviewedCapabilitySearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :labels, <<~SQL.squish,
      jsonb_to_tsvector('english', jsonb_path_query_array(catalog_evidence,
        '$[*].keyvalue() ? (@.key == "subcategory" || @.key == "rationale").value'), '["string"]'::jsonb)
    SQL
      where: "catalog_evidence IS NOT NULL", name: "index_labels_on_reviewed_capability", using: :gin,
      algorithm: :concurrently
  end
end
