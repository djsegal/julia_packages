json.partial! "categories/category", category: @category
json.slug @topic_slug
json.subject($sub_category_map.fetch(@category.name, @category.name))
json.package_count @taxonomy_counts.fetch(@category.name, 0)
