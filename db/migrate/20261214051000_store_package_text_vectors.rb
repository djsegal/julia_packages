class StorePackageTextVectors < ActiveRecord::Migration[8.1]
  # Prose search orders thousands of subject matches by name and description matches.
  def change
    add_column :packages, :name_vector, :virtual, type: :tsvector,
      as: "to_tsvector('english'::regconfig, coalesce(name, ''::character varying)::text)", stored: true
    add_column :packages, :description_vector, :virtual, type: :tsvector,
      as: "to_tsvector('english'::regconfig, coalesce(description, ''::character varying)::text)", stored: true
  end
end
