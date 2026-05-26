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
