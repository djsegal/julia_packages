class IndexSearchRecovery < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages, "lower(name) gist_trgm_ops", name: "index_packages_on_nearest_name",
      using: :gist, algorithm: :concurrently, where: "canonical_package_id IS NULL AND NOT fixture_excluded"
    add_index :packages, :id, name: "index_packages_on_unresolved_source",
      algorithm: :concurrently, where: "NOT registered AND catalog_metadata #>> '{source_authority,status}' = 'unresolved'"
    add_index :packages, :catalog_rank_vector, name: "index_packages_on_catalog_rank_vector",
      using: :gin, algorithm: :concurrently
  end
end
