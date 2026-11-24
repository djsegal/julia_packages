xml.instruct!
xml.feed xmlns: "http://www.w3.org/2005/Atom" do
  xml.id observations_url(**@feed_filter)
  title = case @feed_filter[:kind]
  when "first_registration" then "first observed registrations"
  when "runtime_regression" then "measured runtime regressions"
  else "release, mirror, and runtime observations"
  end
  xml.title [@feed_package&.name, "JuliaPackages #{title}"].compact.join(" · ")
  xml.author { xml.name "JuliaPackages" }
  xml.link rel: "self", href: observations_url(format: :atom, **@feed_filter)
  xml.updated(@observations.first&.fetch("observed_at") || @revision[:catalog_loaded_at])
  @observations.each do |event|
    xml.entry do
      identity = event.values_at("kind", "uuid", "registry", "version", "tree", "revision", "method",
        "registry_before", "registry_after", "phase", "receipt_sha256", "baseline_receipt_sha256")
      xml.id "urn:juliapackages:#{identity.compact.join(':')}"
      registry = event.fetch("registry_name", "General")
      label = {"registry_addition" => "Added to #{registry}", "registry_yank" => "Yanked in #{registry}"}.fetch(event["kind"], event["kind"].capitalize)
      label = archive_observation_label(event["method"]) if event["kind"] == "release"
      runtime = event["kind"] == "runtime_observation"
      label = "#{event["phase"].capitalize} · #{event["status"].humanize} · Julia #{event["julia"]} · #{event["platform"]}" if runtime
      if event["kind"] == "runtime_regression"
        label = ["Measured regression", event["phase"]&.humanize, ("Julia #{event['julia']}" if event["julia"]), event["platform"]].compact.join(" · ")
      end
      xml.title [event.fetch("name"), event["version"], label].compact.join(" · ")
      xml.link href: if event["registry"]
        package_release_url(uuid: event["uuid"], registry: event["registry"], version: event["version"], tree: event["tree"])
      else
        event.fetch("source")
      end
      xml.link rel: "related", href: event["source"] if event["registry"] && event["source"].present?
      if event["kind"] == "runtime_regression" && event["summary"].present?
        xml.summary event["summary"]
      elsif event["registry_transitions"].present?
        xml.summary event["registry_transitions"].map { |transition|
          "#{transition.fetch('observed_at')} · #{transition.fetch('registry_before')} to #{transition.fetch('registry_after')}"
        }.join("\n")
      end
      xml.updated event.fetch("observed_at")
    end
  end
end
