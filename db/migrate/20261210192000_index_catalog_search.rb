class IndexCatalogSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    enable_extension "pg_trgm"
    add_index :packages, "lower(name)", name: "index_packages_on_lower_name", algorithm: :concurrently
    add_index :packages, "lower(name) gin_trgm_ops", name: "index_packages_on_name_trigrams",
      using: :gin, algorithm: :concurrently
    add_index :packages, <<~SQL.squish, name: "index_packages_on_search_vector", using: :gin, algorithm: :concurrently
      (setweight(to_tsvector('english', coalesce(name, '')), 'A') ||
       setweight(to_tsvector('english', coalesce(description, '')), 'B') ||
       setweight(to_tsvector('english', regexp_replace(left(coalesce(search, ''), 65536), '[^[:space:]]{128}[^[:space:]]*', ' ', 'g')), 'D'))
    SQL
  end
end
