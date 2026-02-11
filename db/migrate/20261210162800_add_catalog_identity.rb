class AddCatalogIdentity < ActiveRecord::Migration[8.1]
  def change
    add_column :packages, :uuid, :uuid
    add_column :packages, :repository_url, :string
    add_column :packages, :catalog_metadata, :jsonb, default: {}, null: false
    add_index :packages, :uuid, unique: true
    add_column :labels, :catalog_evidence, :jsonb
  end
end
