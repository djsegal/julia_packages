class IndexPublisherReadmeCoordinates < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :evidence_passages, "package_uuid, (locator->>'commit'), (locator->>'readme_blob')",
      name: "index_evidence_passages_on_publisher_readme_coordinates",
      where: "locator->>'source_scope' = 'verified_publisher_commit' AND locator->>'review_scope' = 'package_readme'",
      algorithm: :concurrently
  end
end
