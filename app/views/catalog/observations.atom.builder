xml.instruct!
xml.feed xmlns: "http://www.w3.org/2005/Atom" do
  xml.id observations_url(**@feed_filter)
  xml.title [@feed_package&.name, "JuliaPackages release, mirror, and runtime observations"].compact.join(" · ")
  xml.author { xml.name "JuliaPackages" }
  xml.link rel: "self", href: observations_url(format: :atom, **@feed_filter)
  xml.updated(@observations.first&.fetch("observed_at") || @revision[:catalog_loaded_at])
  @observations.each do |event|
    xml.entry do
      xml.id "urn:juliapackages:#{event.values_at('kind', 'uuid', 'registry', 'version', 'tree', 'revision', 'method', 'registry_before', 'registry_after', 'phase', 'receipt_sha256').compact.join(':')}"
      registry = event.fetch("registry_name", "General")
      label = {"registry_addition" => "Added to #{registry}", "registry_yank" => "Yanked in #{registry}"}.fetch(event["kind"], event["kind"].capitalize)
      label = archive_observation_label(event["method"]) if event["kind"] == "release"
      runtime = event["kind"] == "runtime_observation"
      label = "#{event["phase"].capitalize} · #{event["status"].humanize} · Julia #{event["julia"]} · #{event["platform"]}" if runtime
      xml.title [event.fetch("name"), event["version"], label].compact.join(" · ")
      xml.link href: if event["registry"]
        package_release_url(uuid: event["uuid"], registry: event["registry"], version: event["version"], tree: event["tree"])
      else
        event.fetch("source")
      end
      xml.link rel: "related", href: event["source"] if event["registry"] && event["source"].present?
      xml.updated event.fetch("observed_at")
    end
  end
end
