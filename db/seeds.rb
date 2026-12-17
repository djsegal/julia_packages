root = ENV.fetch("JULIAPACKAGES_DATA") { Rails.root.join("data").to_s }
julia = ENV.fetch("JULIAPACKAGES_JULIA_ROOT", Rails.root.join("../JuliaPackages.jl"))

CatalogImport.new(
  registry_path: ENV.fetch("JULIAPACKAGES_CATALOG", File.join(root, "catalog.jsonl")),
  delta_path: ENV["JULIAPACKAGES_CATALOG_DELTA"],
  delta_sha256: ENV["JULIAPACKAGES_CATALOG_DELTA_SHA256"],
  dependencies_path: ENV.fetch("JULIAPACKAGES_DEPENDENCIES", File.join(root, "dependencies.tsv")),
  legacy_path: File.join(julia, "data", "packages.csv")
).call
