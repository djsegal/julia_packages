json.array! @subjects do |name, topics|
  category = @category_records[name] || Category.new(name: name, slug: name.parameterize)
  json.partial! "categories/category", category: category
  json.slug name.parameterize
  json.package_count @taxonomy_counts.fetch(name, 0)
  json.subcategories topics do |topic|
    json.name topic
    json.slug topic.parameterize
    json.package_count @taxonomy_counts.fetch(topic, 0)
    json.url cat_url(topic.parameterize, format: :json)
  end
end
