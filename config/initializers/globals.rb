# seeds.rb independent

require "csv"

@julia_pkg_dir = ENV.fetch("JULIAPACKAGES_JULIA_ROOT") { Rails.root.join("../JuliaPackages.jl").expand_path.to_s }

def refresh_category_maps
  $category_map = {}
  path = File.join(@julia_pkg_dir, "data", "decibans.csv")
  $sub_category_map = {}
  historical_rows = File.file?(path) ? CSV.read(path, headers: true) : []
  historical_rows.each do |row|
    category = row["category"]
    subcategory = row["sub_category"]
    ($category_map[category] ||= []) << subcategory if subcategory.present? && subcategory != category
    $category_map[category] ||= []
  end
  if ActiveRecord::Base.connected? && Label.table_exists? && Label.column_names.include?("catalog_evidence")
    Label.where.not(catalog_evidence: nil).distinct.pluck(
      Arel.sql("catalog_evidence->>'category'"), Arel.sql("catalog_evidence->>'subcategory'")
    ).each do |category, subcategory|
      next if category.blank?

      children = ($category_map[category] ||= [])
      children << subcategory if subcategory.present?
    end
  end
  $category_map.transform_values! { |values| values.uniq.sort }

  $sub_category_map = {}
  $category_map.each do |cur_key, cur_values|
    cur_values.each do |cur_value|
      $sub_category_map[cur_value] = cur_key
    end
  end
end

refresh_category_maps()

# seeds.rb dependent

is_migrated = true
begin
  Category.count
rescue
  is_migrated = false
end

if is_migrated

  all_categories = Category.where.not(name: "Trending").order(labels_count: :desc).to_a

  category_names = $category_map.keys
  category_list = all_categories.select { |cur_category| category_names.include? cur_category.name }

  sub_category_names = $category_map.values.flatten
  @sub_categories = all_categories.select { |cur_category| sub_category_names.include? cur_category.name }

  work_category_dict = {}

  category_list.each do |cur_category|
    cur_value = $category_map[cur_category.name]

    cur_sub_categories = @sub_categories.select do |tmp_category|
      cur_value.include? tmp_category.name
    end

    if ( cur_sub_categories.length < 2 )
      @sub_categories.reject! { |sub_category| cur_sub_categories.include? sub_category }
      cur_sub_categories = []
    end

    work_category_dict[cur_category] = cur_sub_categories
  end

  $sub_category_dict = {}

  work_category_dict.each do |cur_key, cur_values|
    cur_values.each do |cur_value|
      $sub_category_dict[cur_value.slug] = cur_key
    end
  end

  $category_dict = {}

  work_category_dict.each do |cur_key, cur_values|
    $category_dict[cur_key.slug] = cur_values
  end

end

$sub_category_dict ||= {}
$category_dict ||= {}
@sub_categories ||= []
