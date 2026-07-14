# == Schema Information
#
# Table name: users
#
#  id             :bigint           not null, primary key
#  name           :string
#  packages_count :integer
#  slug           :string
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#
# Indexes
#
#  index_users_on_packages_count  (packages_count)
#  index_users_on_slug            (slug) UNIQUE
#
class User < ApplicationRecord

  has_many :packages, dependent: :destroy

  extend FriendlyId
  friendly_id :name, use: :slugged

  def unattributed?
    slug == "unknown" && name == "Unknown"
  end

  def display_name
    unattributed? ? "Unattributed packages" : name
  end

  def repository_activity
    # Read at most two receipt keys per repository. Count every eligible origin.
    origins = packages.where.not(uuid: nil).reorder(:id).select(:repository_url, Arel.sql(<<~SQL.squish))
      jsonb_build_object('publisher_repository', COALESCE(catalog_metadata->>'publisher_repository', repository_url),
        'forge', jsonb_build_object('url', catalog_metadata #>> '{forge,url}'),
        'stdlib', catalog_metadata->'stdlib', 'source_authority', catalog_metadata->'source_authority',
        'readme_source_conflict', catalog_metadata->'readme_source_conflict',
        'registry_source_observation', catalog_metadata->'registry_source_observation') AS catalog_metadata
    SQL
    sources = origins.filter_map(&:activity_sources)
      .select { |keys| namespace_url(keys.first) }
      .group_by { |keys| keys.first.downcase }
    return if sources.empty?

    finish = Time.now.utc.to_date.beginning_of_week(:monday)
    start = finish - 84
    sample = sources.sort.first(200)
    rows = sample.filter_map do |_, variants|
      variants.flatten.uniq.sort_by { |url| url == url.downcase ? 1 : 0 }.first(2).filter_map do |url|
        row = Package.repository_activity_at(url)
        row if row && row.values_at("start", "end_exclusive") == [start.iso8601, finish.iso8601]
      end.max_by { |row| row.fetch("observed_at") }
    end
    { start: start, finish: finish, eligible: sources.size, checked: sample.size, known: rows.size,
      commits: rows.sum { |row| row.fetch("weekly_commits").sum } }
  end

  def namespace_url(repository)
    uri = URI.parse(repository.to_s)
    return unless uri.is_a?(URI::HTTPS) && uri.userinfo.nil? &&
      uri.host&.match?(/\A(?:github\.com|codeberg\.org|git\.sr\.ht|bitbucket\.org|gitlab\.(?:[a-z0-9-]+\.)*[a-z]{2,})\z/)

    segments = uri.path.split("/").reject(&:empty?)
    owner = segments[0...-1]
    return if owner.empty? || owner.any? { |part| !part.match?(/\A~?[\w.-]+\z/) || %w[. ..].include?(part) }
    return unless name.casecmp?(uri.host == "github.com" ? owner.join("/") : ([uri.host] + owner).join("/"))

    "https://#{uri.host}/#{owner.join('/')}"
  rescue URI::InvalidURIError
    nil
  end
end
