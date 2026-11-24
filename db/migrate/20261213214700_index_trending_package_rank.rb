class IndexTrendingPackageRank < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  MEASURED_WINDOW = <<~SQL.squish.freeze
    uuid IS NOT NULL AND catalog_metadata->'downloads'->>'start' IS NOT NULL
    AND catalog_metadata->'downloads'->>'end' IS NOT NULL
  SQL

  def change
    # The current window can include packages before a trend is available.
    add_index :packages, "(catalog_metadata->'downloads'->>'end')",
      where: MEASURED_WINDOW, name: "index_packages_on_download_window_end", algorithm: :concurrently

    # Imports update the rank keys with package metadata. Requests read the latest
    # measured window in index order and can skip entries without a trend.
    add_index :packages, <<~SQL.squish,
      (catalog_metadata->'downloads'->>'end') DESC,
      (((catalog_metadata #> '{downloads,trend}')->>'increase')::bigint) DESC,
      id ASC
    SQL
      where: "#{MEASURED_WINDOW} AND catalog_metadata #> '{downloads,trend}' IS NOT NULL",
      name: "index_packages_on_trending_window_rank", algorithm: :concurrently
  end
end
