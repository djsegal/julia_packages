class IndexPackageNameComponents < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :packages, <<~'SQL'.squish, name: "index_packages_on_name_components", using: :gin, algorithm: :concurrently
      regexp_split_to_array(
        lower(regexp_replace(regexp_replace(name,
          '([[:upper:]])([[:upper:]][[:lower:]])', '\1 \2', 'g'),
          '([[:lower:][:digit:]])([[:upper:]])', '\1 \2', 'g')),
        '[^[:alnum:]]+')
    SQL
  end
end
