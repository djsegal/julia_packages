class IndexReleaseDependencyUuids < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages, <<~SQL.squish, name: "index_packages_on_release_dependency_uuids",
      (jsonb_path_query_array(catalog_metadata, '$.registrations[*].dependencies.*.*') ||
       jsonb_path_query_array(catalog_metadata, '$.registrations[*].weak_dependencies.*.*'))
    SQL
      using: :gin, where: "registered", algorithm: :concurrently
  end
end
