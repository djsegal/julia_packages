class IndexPackageSourceHistory < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages, :id, where: "catalog_metadata ? 'source_history'",
      name: "index_packages_on_source_history", algorithm: :concurrently
  end
end
