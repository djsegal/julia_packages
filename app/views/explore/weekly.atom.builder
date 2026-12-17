xml.instruct!
xml.feed xmlns: "http://www.w3.org/2005/Atom" do
  xml.id explore_weekly_url
  xml.title "What's new in Julia packages"
  xml.author { xml.name "JuliaPackages" }
  xml.link rel: "self", href: explore_weekly_url(format: :atom)
  xml.link rel: "alternate", href: explore_weekly_url
  xml.updated(@snapshot[:catalog_loaded_at] || "#{@ending.iso8601}T00:00:00Z")
  { "New and notable" => @notable, "Rising" => @rising, "Major release" => @releases }.each do |label, rows|
    rows.each do |row|
      next unless (package = @packages[row[:id]])

      date = row[:date] || "#{row.fetch(:ending).iso8601}T00:00:00Z"
      link = row[:source] || pkg_url(package)
      xml.entry do
        xml.id row[:source] || explore_weekly_url(anchor: "#{package.uuid}-#{label.parameterize}-#{date.first(10)}")
        xml.title [package.name, row[:tag], label].compact.join(" · ")
        xml.link href: link
        xml.updated date
        if (requests = row[:requests])
          xml.summary "First observed registration #{date.first(10)}. #{requests[:count]} successful user requests from #{requests[:start]} through #{requests[:ending]}."
        elsif row[:growth]
          xml.summary "#{row[:current]} successful user requests in the seven days through #{row[:ending]}, up from #{row[:previous]} in the previous seven days."
        else
          xml.summary "Stable publisher release #{row[:tag]}."
        end
      end
    end
  end
end
