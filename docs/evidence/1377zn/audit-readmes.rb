require "json"
require "digest"
require "csv"

root = ENV.fetch("JULIAPACKAGES_DATA")
prior_path = File.join(root, "maintenance/owner-after-1377zl-readme-coverage/lexical-readme-gap-proof.json")
prior = JSON.parse(File.read(prior_path)).fetch("affected").index_by { |row| row.fetch("uuid") }
review_path = Rails.root.join("../JuliaPackages.jl/docs/evidence/1377zn/readme-source-reviews.jsonl")
reviews = File.readlines(review_path).map { |line| JSON.parse(line) }.index_by { |row| row.fetch("uuid") }
phase = ENV.fetch("README_AUDIT_PHASE")
coverage = CSV.read(File.join(root, "maintenance/1377zn/readme-#{phase}.csv"), headers: true)
facts = []
hash_blob = ->(bytes) { Digest::SHA1.hexdigest("blob #{bytes.bytesize}\0".b + bytes.b) }
Package.transaction do
  Package.connection.execute("SET TRANSACTION READ ONLY")
  Package.where(uuid: prior.keys | reviews.keys).includes(:readme).find_each do |package|
    metadata = package.catalog_metadata
    conflict = metadata["readme_source_conflict"]
    pin = metadata["readme"]
    original = prior[package.uuid]
    review = reviews[package.uuid]
    cached = package.readme
    plain = [package.name, package.description].compact.join(" ")
    if original
      old_raw = JSON.parse(File.read(File.join(root, original.fetch("fixture"))))
      old_raw = (old_raw.dig("forge", "readme") || old_raw).fetch("text")
      raise "Original review blob changed for #{package.uuid}" unless hash_blob.call(old_raw) == original["oid"]
    end
    raw = nil
    if review
      raise "Attribution flag missing for #{package.uuid}" unless conflict&.fetch("status") == "different_publisher_uuid"
      raise "Source shifted for #{package.uuid}" unless conflict.values_at("publisher_readme", "publisher_project") ==
        review.values_at("publisher_readme", "publisher_project")
      raise "Foreign forge survived for #{package.uuid}" if metadata["forge"].present? || package.website.present?
      if (replacement = review["release_readme"])
        key = replacement.values_at("uuid", "registry", "tree").join("-")
        file = File.join(root, "raw/reviewed-release-readmes", "#{key}.json")
        raise "Checked replacement changed for #{package.uuid}" unless Digest::SHA256.file(file).hexdigest == review["release_readme_sha256"]
        raw = JSON.parse(File.read(file)).fetch("text")
        raise "Replacement pin changed for #{package.uuid}" unless pin == replacement && conflict["readme_disposition"] == "checked_release"
        state = "checked_release"
      else
        raise "Foreign cached README survived for #{package.uuid}" unless pin.nil? && !cached&.html && package.search == plain
        state = "suppressed"
      end
    elsif pin&.values_at("source", "oid") == original&.values_at("source", "oid")
      raw = old_raw
      state = "unchanged_exact"
    else
      state = "changed_outside_review"
    end
    if raw
      text = raw.scrub.delete("\0").first(150_000)
      raise "README cache coordinate differs for #{package.uuid}" unless pin["oid"] == hash_blob.call(raw) &&
        cached&.revision == pin["oid"] && cached.source_url == pin["source"]
      raise "README search text differs for #{package.uuid}" unless package.search == "#{plain} #{text}"
    end
    facts << { uuid: package.uuid, name: package.name, restored_1377zm: !!original,
               disposition: state, source: pin&.fetch("source"), blob: pin&.fetch("oid") }
  end
end
raise "Missing audit UUID" unless facts.size == (prior.keys | reviews.keys).size
grouped = facts.group_by { |row| row.fetch(:restored_1377zm) }
counts = grouped.transform_values { |rows| rows.map { |row| row.fetch(:disposition) }.tally }
numeric = %w[exact_cache nonempty lexical conflict].to_h do |field|
  subset = field == "lexical" ? coverage.select { |row| row["nonempty"] == "t" } : coverage
  [field, subset.count { |row| row[field] == "t" }]
end
puts JSON.pretty_generate({ phase: phase, counts: counts, catalog_uuids: coverage.size,
  coverage: numeric, coverage_sha256: Digest::SHA256.file(File.join(root, "maintenance/1377zn/readme-#{phase}.csv")).hexdigest,
  rows: facts })
