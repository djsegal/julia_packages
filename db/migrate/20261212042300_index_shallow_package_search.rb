class IndexShallowPackageSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    # Match PgSearch's weighted simple-dictionary vector, including its text casts.
    add_index :packages, <<~SQL.squish, name: "index_packages_on_shallow_search", using: :gin, algorithm: :concurrently
      (setweight(to_tsvector('simple', coalesce(cast(name AS text), '')), 'A') ||
       setweight(to_tsvector('simple', coalesce(cast(description AS text), '')), 'B'))
    SQL
  end
end
