json.array! @subjects.keys.map { |subject| @links.fetch(subject) }, partial: "categories/category", as: :category
