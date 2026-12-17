class RemoveFuzzyMatchSearch < ActiveRecord::Migration[6.0]
  def self.up
    ActiveRecord::Base.connection.execute("DROP EXTENSION IF EXISTS pg_trgm;")
    ActiveRecord::Base.connection.execute("DROP EXTENSION IF EXISTS fuzzystrmatch;")
  end

  def self.down
    ActiveRecord::Base.connection.execute("CREATE EXTENSION IF NOT EXISTS pg_trgm;")
    # Only the temporary dmetaphone function needs this optional extension.
    if connection.extension_available?("fuzzystrmatch")
      connection.enable_extension("fuzzystrmatch")
    end
  end
end
