class IndexPublisherAliasNames < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages, "lower(catalog_metadata #>> '{publisher_alias,name}')",
      where: "catalog_metadata ? 'publisher_alias'",
      name: "index_packages_on_publisher_alias_name", algorithm: :concurrently
  end
end
