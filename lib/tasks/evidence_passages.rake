namespace :catalog do
  desc "Add revision-pinned passages from the Sandia passage pilot"
  task passages: :environment do
    path = ENV.fetch("JULIAPACKAGES_PASSAGES")
    rows = File.foreach(path).map do |line|
      evidence = JSON.parse(line)
      identity = evidence.values_at("uuid", "registry", "tree", "blob", "kind", "path", "first_line", "last_line")
      {
        id: Digest::SHA256.hexdigest(identity.to_json),
        package_uuid: evidence.fetch("uuid"), tree: evidence.fetch("tree"), kind: evidence.fetch("kind"),
        symbol: evidence["symbol"], excerpt: evidence.fetch("excerpt"),
        locator: evidence.except("uuid", "tree", "kind", "symbol", "excerpt")
      }
    end
    raise ArgumentError, "Duplicate release passage locators" if rows.pluck(:id).uniq.size != rows.size

    inserted = rows.each_slice(1_000).sum do |batch|
      EvidencePassage.insert_all(batch, unique_by: :id, returning: [:id]).rows.size
    end
    puts "Inserted #{inserted} of #{rows.size} passages"
  end
end
