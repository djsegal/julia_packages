class AddReadmeProvenance < ActiveRecord::Migration[8.1]
  def change
    add_column :readmes, :source_url, :string
    add_column :readmes, :revision, :string
  end
end
