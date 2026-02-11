xml.instruct!
xml.feed xmlns: "http://www.w3.org/2005/Atom" do
  xml.id changes_url
  xml.title "JuliaPackages source releases"
  xml.author { xml.name "JuliaPackages" }
  xml.link rel: "self", href: changes_url(format: :atom)
  xml.updated(@events.first&.fetch("published_at") || @revision[:catalog_loaded_at])
  @events.each do |event|
    xml.entry do
      xml.id event.fetch("source")
      xml.title "#{event.fetch('name')} #{event.fetch('tag')}"
      xml.link href: event.fetch("source")
      xml.updated event.fetch("published_at")
    end
  end
end
