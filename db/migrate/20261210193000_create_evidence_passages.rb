class CreateEvidencePassages < ActiveRecord::Migration[8.1]
  def change
    create_table :evidence_passages, id: :string do |table|
      table.uuid :package_uuid, null: false
      table.string :tree, null: false
      table.string :kind, null: false
      table.string :symbol
      table.text :excerpt, null: false
      table.jsonb :locator, null: false
    end
    add_index :evidence_passages, [:package_uuid, :tree]
    add_index :evidence_passages, "lower(symbol)", name: "index_evidence_passages_on_symbol"
    add_index :evidence_passages, "to_tsvector('english', excerpt)",
      name: "index_evidence_passages_on_excerpt", using: :gin
  end
end
