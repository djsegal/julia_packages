class ProjectCurrentJuliaBounds < ActiveRecord::Migration[8.1]
  def up
    add_column :current_evidence_releases, :julia_bounds, :jsonb, null: false, default: []
    CurrentEvidenceRelease.reset_column_information
    Package.unscoped.where.not(uuid: nil).select(:id, :uuid, :catalog_metadata).find_in_batches do |batch|
      rows = batch.flat_map do |package|
        CurrentEvidenceRelease.coordinates(package.uuid, package.catalog_metadata)
          .map { |coordinate| coordinate.merge(package_id: package.id) }
      end
      CurrentEvidenceRelease.upsert_all(rows, unique_by: %i[package_uuid registry version tree],
                                       update_only: [:julia_bounds]) if rows.any?
    end
  end

  def down
    remove_column :current_evidence_releases, :julia_bounds
  end
end
