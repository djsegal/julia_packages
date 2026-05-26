# Match indexed declarations. The indexed coordinates come from Julia BinaryPlatforms.
class ArtifactPlatform
  ARCH = /x86_64|i686|armv[67]l|aarch64|powerpc64le|riscv64/
  OS = { "linux" => "linux", "apple-darwin" => "macos", "unknown-freebsd" => "freebsd",
         "unknown-openbsd" => "openbsd", "w64-mingw32" => "windows" }.freeze
  TRIPLET = /\A(#{ARCH})-(#{Regexp.union(OS.keys)})(\d+(?:\.\d+){0,2})?(?:-(gnu|musl)(eabihf|eabi)?)?(?:-libgfortran([345]))?(?:-(cxx03|cxx11))?(?:-libstdcxx(\d+))?((?:-[a-z0-9_]+\+[a-z0-9_.]+)*)\z/
  VERSION_CAPS = %w[os_version libstdcxx_version].freeze
  VERSION_TAGS = (VERSION_CAPS + %w[libgfortran_version julia_version]).freeze
  STANDARD_TAGS = (%w[arch os libc call_abi cxxstring_abi] + VERSION_TAGS).freeze

  def initialize(query)
    @query = query
    @tags = if query.include?("=")
      attributes(query.split(",").map { |pair| pair.split("=", 2) })
    elsif (match = TRIPLET.match(query))
      arch, os, os_version, libc, call_abi, fortran, cxx, stdcxx, extra = match.captures
      attributes([
        ["arch", arch], ["os", OS.fetch(os)], ["os_version", os_version], ["libc", libc == "gnu" ? "glibc" : libc],
        ["call_abi", call_abi], ["libgfortran_version", fortran], ["cxxstring_abi", cxx],
        ["libstdcxx_version", ("3.4.#{stdcxx}" if stdcxx)]
      ].reject { |_, value| value.nil? } + extra.split("-").reject(&:empty?).map { |pair| pair.split("+", 2) })
    end
    @explicit_tags = @tags&.dup
    @host = @tags && @tags.key?("arch") && @tags.key?("os")
    if @host && @tags["os"] == "linux"
      @tags["libc"] ||= "glibc"
      @tags["call_abi"] ||= "eabihf" if %w[armv6l armv7l].include?(@tags["arch"])
    end
  end

  def match(entry)
    return :match if entry["platform"] == @query

    actual = entry.dig("normalized_platform", "tags")
    return :unknown unless @tags
    unless actual
      if @query.include?("=") && (selectors = entry["selectors"])
        return :match if @explicit_tags.all? { |key, requested| selectors[key] == requested }
        return :mismatch if @explicit_tags.any? { |key, requested| selectors.key?(key) && selectors[key] != requested }
        return :mismatch unless @host
      end
      return :unknown
    end

    shared = @tags.keys & actual.keys
    return :mismatch unless shared.all? { |key| compatible?(key, actual[key], @tags.fetch(key)) }

    missing = @tags.keys - shared
    return :unknown if (missing - STANDARD_TAGS).any?
    return :mismatch if !@host && missing.any?

    :match
  end

  private

  def attributes(pairs)
    tags = pairs.to_h
    return if tags.size != pairs.size ||
      (tags["arch"] && !/\A#{ARCH}\z/.match?(tags["arch"])) ||
      (tags["os"] && !OS.value?(tags["os"]))

    tags
  end

  def compatible?(key, actual, requested)
    return actual == requested unless VERSION_TAGS.include?(key)

    got = numeric_version(actual)
    wanted = numeric_version(requested)
    return actual == requested unless got && wanted
    return (got <=> wanted) <= 0 if VERSION_CAPS.include?(key)
    return got.first(2) == wanted.first(2) if key == "julia_version"

    got == wanted
  end

  def numeric_version(value)
    return unless /\A\d+(?:\.\d+){0,2}\z/.match?(value)

    version = value.split(".").map(&:to_i)
    version + [0] * (3 - version.size)
  end
end
