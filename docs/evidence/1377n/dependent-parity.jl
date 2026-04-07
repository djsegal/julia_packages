using JuliaPackages
using Pkg.Versions: VersionRange

catalog_path, target_uuid, registry_uuid, target_version, result_path = ARGS
target = VersionNumber(target_version)
rows = String[]
for package in catalog(catalog_path)
    package["uuid"] == target_uuid && continue
    for registration in package["registrations"]
        registration["registry"]["uuid"] == registry_uuid || continue
        versions = sort!(collect(keys(registration["versions"])); by=VersionNumber, rev=true)
        for version in versions
            release = registration["versions"][version]
            get(release, "yanked", false) && continue
            tree = get(release, "git-tree-sha1", "")
            occursin(r"^[a-f0-9]{40}$", tree) || continue
            selected = VersionNumber(version)
            claims = String[]
            for (field, compat_field, kind) in (("dependencies", "compat", "direct"),
                                                 ("weak_dependencies", "weak_compat", "weak"))
                dep_rows = registration[field]
                names = unique([name for (range, deps) in dep_rows for (name, uuid) in deps
                                if uuid == target_uuid && selected in VersionRange(range)])
                for name in names
                    uuids = unique([deps[name] for (range, deps) in dep_rows
                                    if haskey(deps, name) && selected in VersionRange(range)])
                    uuids == [target_uuid] || continue
                    bounds = unique([deps[name] for (range, deps) in registration[compat_field]
                                     if haskey(deps, name) && selected in VersionRange(range)])
                    length(bounds) == 1 || continue
                    bound = only(bounds)
                    ranges = bound isa AbstractVector ? bound : [bound]
                    any(range -> target in VersionRange(range), ranges) && push!(claims, kind * "/" * name)
                end
            end
            isempty(claims) && continue
            push!(rows, join((package["uuid"], version, tree, join(sort!(claims), ",")), '\t'))
            break
        end
    end
end
open(result_path, "w") do output
    foreach(row -> println(output, row), sort!(rows))
end
