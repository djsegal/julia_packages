module RegistryDeprecationHelper
  def registry_deprecation_reason(text)
    parts = text.split(/(\[[^\]\n]+\]\(https:\/\/[^\s()]+\))/)
    safe_join(parts.map do |part|
      match = part.match(/\A\[([^\]\n]+)\]\((https:\/\/[^\s()]+)\)\z/)
      next part unless match

      uri = URI.parse(match[2])
      uri.host.present? && uri.userinfo.nil? ? link_to(match[1], uri.to_s, class: "text-indigo-700 underline") : part
    rescue URI::InvalidURIError
      part
    end)
  end
end
