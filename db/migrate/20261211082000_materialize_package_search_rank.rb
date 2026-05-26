class MaterializePackageSearchRank < ActiveRecord::Migration[8.1]
  def change
    add_column :packages, :catalog_rank_vector, :virtual, type: :tsvector, stored: true, as: <<~SQL.squish
      (setweight(to_tsvector('english', coalesce(name, '')), 'A') ||
       setweight(to_tsvector('english', coalesce(description, '')), 'B') ||
       setweight(to_tsvector('english', regexp_replace(left(coalesce(search, ''), 65536), '[^[:space:]]{128}[^[:space:]]*', ' ', 'g')), 'D'))
    SQL
  end
end
