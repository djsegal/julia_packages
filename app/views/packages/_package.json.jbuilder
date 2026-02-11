json.extract! package, :id, :name
json.url pkg_path(package)
json.stdlib package.stdlib if package.stdlib
json.match_reason package.search_reason if package.has_attribute?(:search_reason)
if (manual = package.stdlib_match)
  json.match_evidence manual
elsif (passage = @search_passages&.[](package.try(:search_passage_id)))
  json.match_evidence passage.evidence
end
