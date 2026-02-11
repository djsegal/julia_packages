class IndexCatalogIdentityFilters < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    add_column :packages, :fixture_excluded, :boolean, null: false, default: false
    execute "UPDATE packages SET fixture_excluded = true WHERE catalog_metadata->'fixture_exclusion' IS NOT NULL"
    add_index :packages, :uuid, name: "index_packages_on_stdlib_uuid", algorithm: :concurrently,
              where: "uuid IS NOT NULL AND catalog_metadata->'stdlib' IS NOT NULL"
  end

  def down
    remove_index :packages, name: "index_packages_on_stdlib_uuid", algorithm: :concurrently
    remove_column :packages, :fixture_excluded
  end
end
