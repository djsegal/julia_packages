class AddLegacyPackageAliases < ActiveRecord::Migration[8.1]
  def change
    add_reference :packages, :canonical_package, foreign_key: { to_table: :packages }
    add_check_constraint :packages,
      "canonical_package_id IS NULL OR (uuid IS NULL AND canonical_package_id <> id)",
      name: "legacy_package_alias"
  end
end
