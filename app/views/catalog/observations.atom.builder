xml.instruct!
xml.feed xmlns: "http://www.w3.org/2005/Atom" do
  xml.id observations_url
  xml.title "JuliaPackages release and mirror observations"
  xml.author { xml.name "JuliaPackages" }
  xml.link rel: "self", href: observations_url(format: :atom)
  xml.updated(@observations.first&.fetch("observed_at") || @revision[:catalog_loaded_at])
  @observations.each do |event|
    xml.entry do
      xml.id "urn:juliapackages:#{event.values_at('kind', 'uuid', 'registry', 'version', 'tree', 'revision', 'method', 'registry_before', 'registry_after').compact.join(':')}"
      registry = event.fetch("registry_name", "General")
      label = {"registry_addition" => "Added to #{registry}", "registry_yank" => "Yanked in #{registry}"}.fetch(event["kind"], event["kind"].capitalize)
      xml.title [event.fetch("name"), event["version"], label].compact.join(" · ")
      xml.link href: event["registry_after"] ? package_release_url(uuid: event["uuid"], registry: event["registry"], version: event["version"]) : event.fetch("source")
      xml.updated event.fetch("observed_at")
    end
  end
end
