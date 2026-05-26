class ProjectCurrentEvidenceReleases < ActiveRecord::Migration[8.1]
  def up
    create_table :current_evidence_releases, id: false do |t|
      t.references :package, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.uuid :package_uuid, null: false
      t.text :registry, null: false
      t.text :version, null: false
      t.text :tree, null: false
      t.index %i[package_uuid registry version tree], unique: true
      t.index :package_id
    end
    execute <<~SQL
      INSERT INTO current_evidence_releases (package_id, package_uuid, registry, version, tree)
      SELECT DISTINCT packages.id, packages.uuid, registration->'registry'->>'uuid', latest.version,
                      registration->'versions'->latest.version->>'git-tree-sha1'
      FROM packages
      CROSS JOIN LATERAL (VALUES (catalog_metadata->>'latest_version')) AS latest(version)
      CROSS JOIN LATERAL jsonb_array_elements(catalog_metadata->'registrations') AS registration
      WHERE packages.uuid IS NOT NULL AND latest.version IS NOT NULL
        AND registration->'registry'->>'uuid' IS NOT NULL
        AND registration->'versions'->latest.version->>'git-tree-sha1' IS NOT NULL
        AND registration->'versions'->latest.version->>'yanked' IS DISTINCT FROM 'true'
    SQL
    execute "ANALYZE current_evidence_releases"
  end

  def down
    drop_table :current_evidence_releases
  end
end
