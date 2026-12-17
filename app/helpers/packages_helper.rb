require "uri"

module PackagesHelper
  README_TABLE_TAGS = %w[table caption thead tbody tfoot tr th td colgroup col].freeze

  def package_search_excerpt(passage)
    excerpt = passage.excerpt
    if passage.source_only? && passage.locator["review_scope"] == "package_readme"
      excerpt = excerpt.lines.reject { |line| line.match?(/\A[ \t]*(?:`{3,}|~{3,})(?:[ \t]*[\w+-]+)?[ \t]*\r?\n?\z/) }.join
    end
    return excerpt unless passage.kind.in?(%w[paragraph heading])

    excerpt.gsub(%r{\[([^\[\]\n]+)\]\((?:https?://[^\s)]+|@(?:ref|id)\b[^)\n]*)\)}, '\1')
  end

  def ordered_registry_versions(versions)
    RegistryRelease.ordered_versions(versions)
  end

  def package_name_counts(packages)
    names = packages.filter_map { |package| package.name&.downcase&.delete_suffix(".jl") }.uniq
    return {} if names.empty?

    Package.where("lower(name) IN (?)", names.flat_map { |name| [name, "#{name}.jl"] })
      .pluck(Arel.sql("lower(name)")).map { |name| name.delete_suffix(".jl") }.tally
  end

  def package_issues_url(repository)
    origin = repository.to_s.delete_suffix("/").delete_suffix(".git")
    case origin
    when %r{\Ahttps://github\.com/[\w.-]+/[\w.-]+\z}
      "#{origin}/issues"
    when %r{\Ahttps://gitlab\.com/(?:[\w.-]+/)+[\w.-]+\z}
      "#{origin}/-/issues"
    end
  end

  def package_readme(package)
    html = Nokogiri::HTML.fragment(package.readme.html.to_s)
    html.css("script, style, iframe, object").remove
    html.css("img:not([alt])").each { |image| image["alt"] = "" }
    normalize_readme_anchors(html)
    levels = []
    html.css("h1, h2, h3, h4, h5, h6").each do |heading|
      original = heading.name.delete_prefix("h").to_i
      levels.pop while levels.last && levels.last >= original
      levels << original
      heading.name = "h#{[levels.size + 2, 6].min}"
    end
    html.css("a[href]").each do |link|
      next if link.text.strip.present? || link["aria-label"].present? || link["title"].present? ||
        link.css("img[alt]").any? { |image| image["alt"].present? }

      uri = URI.parse(link["href"])
      destination = uri.host || uri.path.to_s.split("/").last
      if destination.present?
        link["title"] = "Open #{destination}"
      else
        link.remove_attribute("href")
      end
    rescue URI::Error
      link.remove_attribute("href")
    end
    source = package.readme.source_url.to_s
    if source.start_with?("https://storage.julialang.net/package/")
      html.css("a[href], img[src]").each do |node|
        attribute = node.name == "a" ? "href" : "src"
        value = node[attribute]
        next if value.match?(%r{\A(?:https?://|#)}i)

        if node.name == "a"
          node.remove_attribute(attribute)
        else
          node.replace(Nokogiri::XML::Text.new(node["alt"].to_s, node.document))
        end
      end
      return sanitize_readme(html)
    end
    repository = package.repository_url.presence || package.github_url
    match = %r{\Ahttps://github\.com/([\w.-]+/[\w.-]+?)(?:\.git)?/?\z}.match(repository.to_s)
    if match
      metadata = package.catalog_metadata
      commit = source[%r{/blob/([0-9a-f]{40,64})/}, 1] ||
        metadata.dig("forge", "defaultBranchRef", "target", "oid")
      commit = "HEAD" unless commit.to_s.match?(/\A[0-9a-f]{40,64}\z/)
      subdir = metadata["subdir"].to_s.split("/").reject(&:empty?).map { |part| CGI.escapeURIComponent(part) }.join("/")
      folder = [commit, subdir.presence].compact.join("/")
      html.css("a[href], img[src]").each do |node|
        attribute = node.name == "a" ? "href" : "src"
        value = node[attribute]
        next if value.start_with?("#")

        begin
          uri = URI.parse(value)
          next if uri.absolute? || uri.host
          if value.start_with?("/cache/build/")
            node.remove_attribute(attribute)
            next
          end

          base = node.name == "a" ? "https://github.com/#{match[1]}/blob" : "https://raw.githubusercontent.com/#{match[1]}"
          root_path = value.start_with?("/")
          if root_path && node.name == "a" && uri.path.end_with?("/")
            base = "https://github.com/#{match[1]}/tree"
          end
          path = root_path ? commit : folder
          node[attribute] = URI.join("#{base}/#{path}/", value.delete_prefix("/")).to_s
        rescue URI::Error
          node.remove_attribute(attribute)
        end
      end
    end
    sanitize_readme(html)
  end

  private

  def normalize_readme_anchors(html)
    headings = %w[h1 h2 h3 h4 h5 h6]
    original_ids = html.css(headings.map { |tag| "#{tag}[id]" }.join(",")).map { |node| [node, node["id"]] }
    references = html.css("li[id], p[id], span[id], img[id], a[id], a:not([href])[name]").map do |node|
      [node, node["id"] || node["name"]]
    end
    html.css("[id], a[name]").each do |node|
      node.remove_attribute("id")
      node.remove_attribute("name") if node.name == "a"
    end
    targets = {}
    add_target = lambda do |heading, fragment|
      next unless heading && fragment.valid_encoding? && fragment.bytesize <= 200 &&
        fragment.match?(/\A[\p{L}\p{M}\p{N}_.!-]+\z/) && !targets.key?(fragment)

      heading["id"] ||= "package-readme-#{fragment}"
      targets[fragment] = "##{heading["id"]}"
    end
    original_ids.each { |heading, id| add_target.call(heading, id) }
    html.css('a.anchor[href^="#"]').each do |link|
      next if link.text.strip.present? || link.at_css("img")

      heading = link.ancestors.find { |node| headings.include?(node.name) }
      heading ||= link.previous_element if headings.include?(link.previous_element&.name)
      next unless heading

      add_target.call(heading, URI::DEFAULT_PARSER.unescape(link["href"].delete_prefix("#")))
      link.remove
    end
    references.each { |node, id| add_target.call(node, id) }
    # Pandoc spells out emoji in IDs. GitHub drops them but keeps adjacent spaces as hyphens.
    original_ids.each do |heading, _|
      next unless heading.text.match?(/\p{So}/)

      fragment = heading.text.strip.downcase.gsub(/[^\p{L}\p{M}\p{N}_ -]/, "").tr(" ", "-")
      add_target.call(heading, fragment)
    end
    # Preserve exact IDs first. Only accept a case variant when it identifies a single target.
    folded = targets.group_by { |id, _| id.downcase }
    html.css('a[href^="#"]').each do |link|
      fragment = URI::DEFAULT_PARSER.unescape(link["href"].delete_prefix("#"))
      next unless fragment.valid_encoding?

      key = targets.key?(fragment) ? fragment : fragment.delete_prefix("user-content-")
      variants = folded[key.downcase]
      target = targets[key] || (variants.first.last if variants&.one?)
      if target
        link["href"] = target
      elsif !%w[install readme].include?(fragment)
        # Keep the author's label when the README has no matching destination.
        link.remove_attribute("href")
      end
    end
  end

  def sanitize_readme(html)
    sanitizer = ActionView::Base.safe_list_sanitizer.class
    sanitize(html.to_html, tags: sanitizer.allowed_tags.to_a + README_TABLE_TAGS,
             attributes: sanitizer.allowed_attributes.to_a + %w[scope colspan rowspan id aria-label])
  end
end
