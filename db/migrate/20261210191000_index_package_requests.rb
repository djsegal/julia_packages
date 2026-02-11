class IndexPackageRequests < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages,
      "((catalog_metadata->'downloads'->>'successful_user_requests')::bigint) DESC NULLS LAST, updated DESC, id",
      where: "catalog_metadata->>'downloads' IS NOT NULL",
      name: "index_packages_on_request_rank", algorithm: :concurrently
  end
end
