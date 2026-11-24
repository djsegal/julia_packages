module CatalogHelper
  def highlight_package_match(text)
    terms = @package_highlight_terms ||= package_query.to_s.sub(/\.jl\z/i, "").scan(/[\p{L}\p{N}_]+/).uniq
    return text if terms.empty?

    pattern = @package_highlight_pattern ||= /(#{Regexp.union(terms.sort_by { |term| -term.length }).source})/i
    safe_join(text.to_s.split(pattern).map.with_index { |part, index| index.odd? ? tag.mark(part) : part })
  end

  def source_line_label(lines)
    positions = Array(lines).compact.uniq
    if positions.one?
      "line #{positions.first}"
    elsif positions.any?
      "lines #{positions.join('–')}"
    end
  end

  def archive_observation_label(method)
    case method
    when "verified_exact_tree" then "Verified release source tree"
    when /\Ahttp_(\d{3})\z/ then "Archive request returned HTTP #{Regexp.last_match(1)}"
    when "compressed_size_limit" then "Archive exceeded the compressed size limit"
    when "uncompressed_size_limit" then "Archive exceeded the expanded size limit"
    when "member_limit" then "Archive exceeded the file count limit"
    when "unsupported_member" then "Archive contains an unsupported file entry"
    else
      "Release archive check#{": #{method.to_s.humanize}" if method.present?}"
    end
  end
end
