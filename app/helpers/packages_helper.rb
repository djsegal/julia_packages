require "uri"

module PackagesHelper
  README_TABLE_TAGS = %w[table caption thead tbody tfoot tr th td colgroup col].freeze

  def ordered_registry_versions(versions)
    RegistryRelease.ordered_versions(versions)
  end

  def package_readme(package)
    html = Nokogiri::HTML.fragment(package.readme.html.to_s)
    html.css("script, style, iframe, object").remove
    html.css("img:not([alt])").each { |image| image["alt"] = "" }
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
    rescue URI::InvalidURIError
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
        begin
          uri = URI.parse(value)
          next if uri.absolute? || uri.host || value.start_with?("#", "/")

          base = node.name == "a" ? "https://github.com/#{match[1]}/blob" : "https://raw.githubusercontent.com/#{match[1]}"
          node[attribute] = URI.join("#{base}/#{folder}/", value).to_s
        rescue URI::InvalidURIError
          next
        end
      end
    end
    sanitize_readme(html)
  end

  private

  def sanitize_readme(html)
    sanitizer = ActionView::Base.safe_list_sanitizer.class
    sanitize(html.to_html, tags: sanitizer.allowed_tags.to_a + README_TABLE_TAGS,
             attributes: sanitizer.allowed_attributes.to_a + %w[scope colspan rowspan])
  end
end
