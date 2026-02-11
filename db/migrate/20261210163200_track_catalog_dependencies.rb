class TrackCatalogDependencies < ActiveRecord::Migration[8.1]
  def change
    add_column :dependencies, :catalog, :boolean, null: false, default: false
    add_index :dependencies, [:depender_id, :dependee_id], unique: true,
      where: "catalog", name: "index_catalog_dependencies_on_pair"
  end
end
