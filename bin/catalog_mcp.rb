#!/usr/bin/env ruby
# Local read-only MCP tools backed by the same JSON endpoints as the catalog.
require "json"
require "net/http"
require "uri"

PROTOCOL = "2025-11-25"
PORT = Integer(ENV.fetch("JULIAPACKAGES_MCP_PORT", "3777"), 10)
raise ArgumentError, "Expected a local catalog port" unless (1024..65_535).cover?(PORT)
HOST = ENV.fetch("JULIAPACKAGES_MCP_HOST", "127.0.0.1")
raise ArgumentError, "Expected a loopback catalog host" unless %w[127.0.0.1 ::1].include?(HOST)
ORIGIN = "http://#{HOST == '::1' ? '[::1]' : HOST}:#{PORT}"
UUID = /\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/i
TOOLS = {
  "search" => ["Find packages or declared Pkg apps with optional topic, registration, and declared Julia version filters. Choose an evidence scope for release passages, publisher READMEs, or verified manual anchors. An empty query with a package UUID previews its evidence. Pass summary=compact to omit the stdlib symbol map from package search results.", %w[query], %w[scope version package topic registration depth julia_version summary]],
  "get_package" => ["Read release, registry, build, and evidence fields for a Julia package.", %w[uuid]],
  "get_release" => ["Read an exact registry release, including declared Pkg apps, and optionally compare runtime and artifact evidence. For a stored diff supply comparison_snapshot, tree, compare_version and compare_tree without runtime or platform filters.", %w[uuid registry version], %w[tree julia_version platform compare_version compare_tree comparison_snapshot]],
  "get_release_dependents" => ["Read same-registry dependent releases whose declared bounds include this version, optionally with exact downstream static references and selected assertion receipts.", %w[uuid registry version], %w[tree symbol after snapshot]],
  "get_example" => ["Read a documented usage example. Supply registry and version together for an exact release, with an optional tree pin.", %w[uuid], %w[registry version tree]],
  "list_comparisons" => ["Read the available evidence-backed comparison guides.", []],
  "compare" => ["Compare two packages by name, UUID, or /p/ path for an optional task or Julia runtime version.", %w[left right], %w[task topic julia_version]],
  "list_topics" => ["Read reviewed topic slugs and distinct package counts for the search topic filter.", []],
  "coverage" => ["Read dated discovery, mirror, and local build census counts.", []]
}.freeze

def tool_list
  TOOLS.map do |name, (description, keys, optional)|
    { name:, description:, inputSchema: { type: "object", properties: (keys + Array(optional)).to_h { |key|
      [key, { type: "string", minLength: (name == "search" && %w[query scope version julia_version].include?(key) ? 0 : 1),
              maxLength: (key == "after" ? 1024 : 200) }]
    }, required: keys, additionalProperties: false } }
  end
end

def read_catalog(path, query = {})
  uri = URI(ORIGIN + path)
  uri.query = URI.encode_www_form(query) unless query.empty?
  # The preview uses local transport even when the caller has HTTP_PROXY configured.
  Net::HTTP.start(uri.hostname, uri.port, nil, open_timeout: 2, read_timeout: 15) do |http|
    http.request(Net::HTTP::Get.new(uri)) do |response|
      raise IOError, "Catalog HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess) || %w[400 410].include?(response.code)

      body = +""
      response.read_body do |chunk|
        body << chunk
        raise IOError, "Catalog response exceeded 2 MiB" if body.bytesize > 2 * 1024 * 1024
      end
      if response.code == "400"
        error = JSON.parse(body)["error"] unless body.empty?
        raise ArgumentError, error || "Catalog HTTP 400"
      end
      return JSON.parse(body)
    end
  end
end

def call_tool(params)
  name = params["name"]
  _, keys, optional = TOOLS[name]
  arguments = params.fetch("arguments", {})
  unless keys && arguments.is_a?(Hash) && (keys - arguments.keys).empty? &&
      (arguments.keys - keys - Array(optional)).empty?
    raise ArgumentError, "Unknown tool or invalid arguments"
  end

  unless arguments.all? { |key, value|
    preview_query = key == "query" && UUID.match?(arguments["package"].to_s)
    minimum = name == "search" && (preview_query || %w[scope version julia_version].include?(key)) ? 0 : 1
    value.is_a?(String) && value.length <= (key == "after" ? 1024 : 200) && value.strip.length >= minimum
  }
    raise ArgumentError, "Arguments must be strings within their schema limits"
  end
  route = name == "get_example" && arguments.size == 1 ? "get_package" : name
  data = case route
  when "search"
    if arguments["scope"] || arguments["version"] || arguments["package"]
      if arguments.key?("depth")
        raise ArgumentError, "Depth filters package search"
      end

      raise ArgumentError, "Summary mode applies to package search" if arguments.key?("summary")

      read_catalog("/api/v1/evidence", { search: arguments.fetch("query") }
        .merge(arguments.slice("scope", "version", "package", "topic", "registration", "julia_version")))
    else
      read_catalog("/api/v1/search", { search: arguments.fetch("query") }.merge(arguments.slice("topic", "registration", "depth", "julia_version", "summary")))
    end
  when "compare"
    read_catalog("/api/v1/compare", arguments)
  when "list_comparisons"
    read_catalog("/api/v1/compare").slice("schema_version", "catalog_revision", "guides")
  when "list_topics"
    read_catalog("/api/v1/topics")
  when "coverage"
    read_catalog("/api/v1/coverage", summary: "compact")
  when "get_release", "get_release_dependents", "get_example"
    uuid, registry, version = arguments.values_at("uuid", "registry", "version")
    unless UUID.match?(uuid) && UUID.match?(registry) && /\A[0-9][0-9A-Za-z.+-]*\z/.match?(version)
      raise ArgumentError, "Expected package and registry UUIDs and a release version"
    end
    path = "/api/v1/releases/#{uuid.downcase}/#{registry.downcase}/#{version}"
    if name == "get_release_dependents"
      read_catalog("#{path}/dependents", arguments.slice("tree", "symbol", "after", "snapshot"))
    elsif name == "get_example"
      if arguments.key?("tree") && !/\A[0-9a-f]{40}\z/.match?(arguments["tree"])
        raise ArgumentError, "Expected an exact release tree hash"
      end

      read_catalog(path, arguments.slice("tree")).slice("schema_version", "catalog_revision", "uuid",
                                                      "registry", "version", "source_tree", "documented_example")
    elsif arguments.key?("comparison_snapshot")
      unless /\A[a-f0-9]{64}\z/.match?(arguments["comparison_snapshot"]) &&
          %w[tree compare_tree].all? { |key| /\A[a-f0-9]{40}\z/.match?(arguments[key]) } &&
          /\A[0-9][0-9A-Za-z.+-]*\z/.match?(arguments["compare_version"])
        raise ArgumentError, "Stored comparisons require a snapshot SHA-256, both tree hashes and a comparison version"
      end
      if arguments.key?("julia_version") || arguments.key?("platform")
        raise ArgumentError, "Stored comparisons cannot filter current runtime or platform evidence"
      end

      read_catalog(path, arguments.slice("comparison_snapshot", "tree", "compare_version", "compare_tree"))
    else
      read_catalog(path, arguments.slice("tree", "julia_version", "platform", "compare_version", "compare_tree"))
    end
  when "get_package"
    uuid = arguments.fetch("uuid")
    raise ArgumentError, "Expected a package UUID" unless UUID.match?(uuid)

    package = read_catalog("/api/v1/packages/#{uuid}")
    fields = %w[uuid name latest_version documented_example schema_version catalog_revision]
    fields += %w[stdlib install] if package["stdlib"]
    name == "get_example" && !package["status"] ? package.slice(*fields) : package
  end
  { content: [{ type: "text", text: JSON.generate(data) }], structuredContent: data }
rescue IOError, SystemCallError, Timeout::Error => error
  { content: [{ type: "text", text: error.message }], isError: true }
end

def dispatch(request)
  unless request.is_a?(Hash) && request["jsonrpc"] == "2.0" && request["method"].is_a?(String)
    return { jsonrpc: "2.0", id: nil, error: { code: -32600, message: "Invalid Request" } }
  end
  return unless request.key?("id")

  params = request.fetch("params", {})
  raise ArgumentError, "Expected an object for params" unless params.is_a?(Hash)

  response = { jsonrpc: "2.0", id: request["id"] }
  response[:result] = case request["method"]
  when "initialize"
    { protocolVersion: PROTOCOL, serverInfo: { name: "JuliaPackages", version: "1.0" }, capabilities: { tools: {} } }
  when "ping"
    {}
  when "tools/list"
    { tools: tool_list }
  when "tools/call"
    call_tool(params)
  else
    return response.merge(error: { code: -32601, message: "Method not found" })
  end
  response
rescue ArgumentError => error
  { jsonrpc: "2.0", id: request["id"], error: { code: -32602, message: error.message } }
end

return unless $PROGRAM_NAME == __FILE__

# MCP stdio uses UTF-8 independently of the caller's locale.
$stdin.set_encoding(Encoding::UTF_8)
$stdout.set_encoding(Encoding::UTF_8)
$stdout.sync = true
while (line = $stdin.gets("\n", 65_537))
  if line.bytesize > 65_536
    line = $stdin.gets("\n", 65_537) while line && !line.end_with?("\n")
    puts JSON.generate(jsonrpc: "2.0", id: nil, error: { code: -32600, message: "Request exceeded 64 KiB" })
    next
  end
  begin
    response = dispatch(JSON.parse(line))
    puts JSON.generate(response) if response
  rescue JSON::ParserError
    puts JSON.generate(jsonrpc: "2.0", id: nil, error: { code: -32700, message: "Parse error" })
  end
end
