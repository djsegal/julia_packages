json.array! @packages do |package|
  json.partial! "packages/package", package: package
  json.downloads package.catalog_metadata["downloads"]&.except("daily_counts")
end
