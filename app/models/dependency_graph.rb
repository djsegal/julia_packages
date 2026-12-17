# Browse declared relationships without treating them as a resolved environment.
class DependencyGraph
  DIRECTIONS = {
    "required" => %i[depender_id dependee_id],
    "used_by" => %i[dependee_id depender_id]
  }.freeze

  def initialize(package, direction)
    @root = package.id
    @from, @to = DIRECTIONS.fetch(direction)
  end

  def direct
    Package.where(id: edges.where(@from => @root).select(@to)).where.not(id: @root)
  end

  def indirect?
    # Every longer path first leaves the direct set at a two-hop neighbor.
    candidates = edges.where(@from => direct.select(:id)).select(@to)
    indirect_only(candidates).exists? || indirect_only(legacy).exists?
  end

  def indirect
    # UNION on IDs visits each package once, including cycles and diamonds.
    # Only direct edges participate in traversal. Preserve older recorded results separately.
    ids = Dependency.sanitize_sql_array([<<~SQL, @root])
      WITH RECURSIVE reachable(id) AS (
        SELECT ?::bigint
        UNION
        SELECT edge.#{@to}
        FROM reachable
        JOIN dependencies edge ON edge.#{@from} = reachable.id AND edge.shallow
        JOIN packages target ON target.id = edge.#{@to}
          AND target.canonical_package_id IS NULL AND NOT target.fixture_excluded
      )
      SELECT id FROM reachable
    SQL
    candidates = Package.where("packages.id IN (#{ids})").or(Package.where(id: legacy))
    candidates.where.not(id: @root).where.not(id: direct.select(:id))
  end

  private

  def edges
    Dependency.where(shallow: true)
  end

  def legacy
    Dependency.where(@from => @root, shallow: false).select(@to)
  end

  def indirect_only(ids)
    Package.where(id: ids).where.not(id: @root).where.not(id: direct.select(:id))
  end
end
