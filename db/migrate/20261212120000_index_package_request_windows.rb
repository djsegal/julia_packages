class IndexPackageRequestWindows < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages, <<~SQL.squish,
      (catalog_metadata->'downloads'->>'end') DESC NULLS LAST,
      (catalog_metadata->'downloads'->>'start') DESC NULLS LAST,
      ((catalog_metadata->'downloads'->>'successful_user_requests')::bigint) DESC NULLS LAST,
      updated DESC, id ASC
    SQL
      where: <<~SQL.squish, name: "index_packages_on_request_window_rank", algorithm: :concurrently
        uuid IS NOT NULL
        AND catalog_metadata->'downloads'->>'start' IS NOT NULL
        AND catalog_metadata->'downloads'->>'end' IS NOT NULL
        AND (catalog_metadata->'downloads'->>'successful_user_requests')::bigint IS NOT NULL
      SQL
  end
end
