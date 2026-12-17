# Optional preview rows enhance a matched catalog. Rails search works without them.
folder = ENV["JULIAPACKAGES_WEB_CATALOG"].presence || ENV["JULIAPACKAGES_PRIVATE_DIST"]
if folder.present? && File.directory?(folder)
  require Rails.root.join("lib/browser_rows")
  Rails.configuration.x.package_browser = BrowserRows.new(Pathname.new(folder).realpath)
end
