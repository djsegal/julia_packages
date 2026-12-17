require "csv"

namespace :custom_seed do
  desc "Refresh package rows and their rendered evidence in one transaction"
  task catalog_refresh: :environment do
    Package.transaction do
      Rails.application.load_seed
      Rake::Task["custom_seed:catalog_readmes"].invoke
      passages = Rake::Task["catalog:passages"]
      passages.invoke
      passages.reenable
      passages.invoke("publisher_citations")
    end
  end

  desc "Reconcile reviewed legacy package aliases independently of a catalog refresh"
  task :legacy_aliases, [:slug] => :environment do |_, args|
    slugs = [args[:slug], *args.extras].compact
    Package.transaction do
      Package.connection.execute("SELECT pg_advisory_xact_lock(#{CatalogImport::LOCK_ID})")
      LegacyPackageAliases.apply(CatalogImport::LEGACY_ALIASES, slugs: slugs)
    end
  end

  desc "Import preserved README snapshots for matching package repositories"
  task readmes: :environment do
    root = Pathname.new(ENV.fetch("JULIAPACKAGES_JULIA_ROOT", Rails.root.join("../JuliaPackages.jl")))
    normalize = ->(url) { url.to_s.downcase.delete_suffix("/").delete_suffix(".git") }
    packages = Package.select(:id, :name, :repository_url, :github_url, :description)
      .where.not(PackageSearch::STDLIB)
      .group_by { |package| [package.name.downcase, normalize.call(package.repository_url.presence || package.github_url)] }
    existing = Readme.pluck(:package_id).to_set
    count = 0

    CSV.foreach(root.join("data/packages.csv"), headers: true) do |row|
      name = row["package"].to_s.downcase
      next unless name.match?(/\A[a-z0-9_]+\z/)

      matches = packages[[name, normalize.call(row["github_url"])]]
      next unless matches&.one?

      package = matches.first
      next if existing.include?(package.id)

      source = root.join("data/readme_html", "#{name}.txt")
      text = root.join("data/readme_search", "#{name}.txt")
      next unless source.file?

      html = source.read.scrub.delete("\0")
      search = text.file? ? text.read.scrub.delete("\0") : nil
      Readme.transaction do
        Readme.create!(package_id: package.id, html: html, is_empty: html.blank?)
        package.update_columns(search: [package.name, package.description, search].compact.join(" "))
      end
      existing.add(package.id)
      count += 1
    end
    puts "Imported #{count} preserved READMEs"
  end
end

namespace :custom_seed do
  desc "Load current catalog README blobs and repair missing lexical search text"
  task catalog_readmes: :environment do
    require "rdoc"

    root = ENV.fetch("JULIAPACKAGES_DATA") { Rails.root.join("data").to_s }
    cache = CatalogReadmeCache.new(root)
    current = Readme.pluck(:package_id, :revision, :source_url, :is_empty).to_h { |id, oid, source, empty| [id, [oid, source, empty]] }
    escaped_tables = Readme.where("html LIKE ?", "%&lt;table%").pluck(:package_id).to_set
    targets = Hash.new { |hash, key| hash[key] = [] }
    keys = Hash.new { |hash, key| hash[key] = [] }
    Package.where("catalog_metadata->'readme'->>'oid' IS NOT NULL")
      .where.not(PackageSearch::STDLIB)
      .where("catalog_metadata #>> '{source_authority,status}' IS DISTINCT FROM 'unresolved'")
      .pluck(:id, :name, :description, :uuid, Arel.sql("catalog_metadata->'readme'"),
             Arel.sql("catalog_metadata->'label_review'->'readme_conflict'->>'revision'"),
             Arel.sql("packages.search IS NULL OR packages.search = concat_ws(' ', packages.name, packages.description)")).each do |id, name, description, uuid, evidence, disputed, search_missing|
        source, oid = evidence.values_at("source", "oid")
        next unless (source&.match?(%r{/README\.md\z}i) || evidence["source_kind"] == "release_tree")
        lookup = cache.keys(uuid, evidence)
        next if lookup.empty?

        cached_oid, cached_source, cached_empty = current[id]
        same_readme = [oid, source] == [cached_oid, cached_source]
        if same_readme
          if oid == disputed || cached_empty
            Package.where(id: id).update_all(search: [name, description].compact.join(" ")) unless search_missing
            next
          end
          next unless search_missing || escaped_tables.include?(id)
        end

        targets[oid] << [id, name, description, source, disputed, !same_readme || search_missing]
        keys[oid].concat(lookup)
      end

    count = 0
    plain_text = 0
    import = lambda do |oid, raw|
      text = raw.scrub.delete("\0").first(150_000)
      html = begin
        RDoc::Markdown.parse(text).accept(RDoc::Markup::ToHtml.new)
      rescue RDoc::Markdown::ParseError
        plain_text += 1
        "<pre>#{ERB::Util.html_escape(text)}</pre>"
      end
      targets.delete(oid).each do |id, name, description, source, disputed, reindex|
        Readme.transaction do
          readme = Readme.find_or_initialize_by(package_id: id)
          readme.update!(revision: oid, source_url: source, html: html, is_empty: text.blank?)
          if reindex
            searchable_readme = text unless oid == disputed || text.blank?
            Package.where(id: id).update_all(search: [name, description, searchable_readme].compact.join(" "))
          end
        end
        count += 1
      end
    end
    keys.each do |oid, paths|
      paths.uniq.each do |path|
        next unless (blob = cache.read(path, targets, expected: oid))

        import.call(*blob)
        break
      end
    end
    cache.each_fallback(targets, &import) unless targets.empty?
    puts "Imported or reindexed #{count} catalog README blobs (#{plain_text} plain-text fallbacks)"
  end

  desc "Import rendered README text matching the current source and Git blob"
  task current_readmes: :environment do
    root = ENV.fetch("JULIAPACKAGES_DATA") { Rails.root.join("data").to_s }
    package_ids = Package.where.not(repository_url: nil)
      .where.not(PackageSearch::STDLIB)
      .where("catalog_metadata->>'subdir' IS NULL")
      .pluck(:id, :repository_url)
      .group_by { |_, url| url.downcase.delete_suffix("/") }
    count = 0

    File.foreach(File.join(root, "rendered-readmes.jsonl")) do |line|
      evidence = JSON.parse(line)
      matches = package_ids[evidence.fetch("repository").downcase]
      next unless matches&.one?

      oid, source, raw = evidence.values_at("revision", "source_url", "text")
      next unless source.present? && CatalogReadmeCache.verified_blob?(oid, raw)

      package = Package.find(matches.first.first)
      metadata = package.catalog_metadata
      next unless metadata["readme"]&.values_at("oid", "source") == [oid, source]
      next if package.unresolved_source? || metadata["readme_source_conflict"].present?
      next if metadata.dig("label_review", "readme_conflict", "revision") == oid

      readme = package.readme || package.build_readme
      text = raw.delete("\0")
      search = [package.name, package.description, text.presence].compact.join(" ")
      readme.assign_attributes(source_url: source, revision: oid, html: evidence.fetch("html").delete("\0"), is_empty: text.blank?)
      next unless readme.changed? || package.search != search

      Readme.transaction do
        readme.save! if readme.changed?
        package.update_columns(search: search) if package.search != search
      end
      count += 1
    end
    puts "Imported #{count} current READMEs"
  end
end
