class IndexPackageReleaseConflictOwners < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages, :uuid, name: "index_packages_with_release_identity_conflicts",
      where: <<~SQL.squish, algorithm: :concurrently
        (catalog_metadata ? 'release_identity_conflicts')
        OR (catalog_metadata #> '{readme_source_conflict,release_project_conflict}') IS NOT NULL
      SQL
  end
end
