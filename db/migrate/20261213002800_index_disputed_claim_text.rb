class IndexDisputedClaimText < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages, "lower((catalog_metadata #> '{source_authority,claims}')::text) gin_trgm_ops",
      using: :gin, algorithm: :concurrently, name: "index_packages_on_disputed_claim_text",
      where: "NOT registered AND catalog_metadata #>> '{source_authority,status}' = 'unresolved'"
  end
end
