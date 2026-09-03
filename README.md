# JuliaPackages

JuliaPackages is a server-rendered catalog of packages for the Julia language. It includes a Rails site and API and uses the same package and label snapshots as [JuliaPackages.jl](https://github.com/djsegal/JuliaPackages.jl).

## Local development

Install Ruby 4.0, Node, and PostgreSQL. The Sandia development profile puts build caches, gems, and mutable catalog data on the external volume.

```sh
. bin/dev_env.sh
bundle install
npm ci
npm run build
bin/rails tailwindcss:build
bin/rails db:create db:migrate
bin/rails db:seed
bin/rails server -b 127.0.0.1
```

Start PostgreSQL with a Unix socket in `JULIAPACKAGES_PG_SOCKET` when using this profile. Set `JULIAPACKAGES_CATALOG` to a generated catalog JSONL file if it lives outside the default location. `db:seed` updates data in place by UUID and preserves existing slugs. The Julia checkout is an adjacent directory by default. Override it with `JULIAPACKAGES_JULIA_ROOT`.

```sh
bin/rails test
bin/rails test:system
```

Restore archived README snapshots with `bin/rails custom_seed:readmes`. After the Julia reader produces `rendered-readmes.jsonl`, run `bin/rails custom_seed:current_readmes` to apply current evidence to exact repository matches.

## Interfaces

- `/p/:slug` has a canonical, server-rendered package page.
- `/api/v1/packages` returns up to 100 verified records in UUID order. Pass `next_cursor` back as `after` with the same filters. For shipped libraries, use `registration=stdlib`.
- `/api/v1/packages/:uuid` includes registration, source, and label provenance. `homepage` is the project website. `documentation` is the selected manual, with its source and version context in `documentation_evidence` when reviewed.
- When available, `downloads.daily_counts` on package detail and MCP `get_package` contains 30 consecutive daily counts starting at `downloads.start` and ending at `downloads.end`, inclusive. The series uses successful user requests (HTTP 200 and 302). A null means no observation. A zero is an observed count.
- `/api/v1/search`, `/api/v1/evidence`, and `/api/v1/compare` serve package search, pinned passages, and comparison.
- Package search applies topic and registration filters before ranking distinct release-evidence UUIDs. `depth=shallow` restricts the package search to names and descriptions. Evidence search separately accepts `scope` and an explicit `version`.
- Pass `summary=compact` to package search, package listing, or MCP package search to omit `stdlib.symbols` from each result. Package detail and evidence still expose the complete bindings and cited matches.
- Package search and listing accept `julia_version` in major.minor.patch format. Matching records include current non-yanked registry coordinates whose Julia bounds admit that version. Local resolution and runtime results have their own evidence. The MCP package search accepts the same filter.
- A release passage supplies an internal `url`, registry, version, tree, blob, and source span. Its `source` is set for a matched public commit file or a proven public archive retrieval. A shipped manual anchor supplies the Julia runtime version, the shipped library version, and any documented overload anchors. Implementation links require a separate source proof.
- The coverage endpoint reports dated search corpus counts. Bulk JSONL includes stdlib manual anchors and reviewed package metadata. Retrieve passage text through the evidence API.
- `/api/v1/releases/:uuid/:registry/:version` identifies a specific registry release and tree and returns matching citation and advisory evidence when available.
- Pass `compare_version` to compare with another release in the same registry. `tree` and `compare_tree` pin both sides. `julia_version` checks registry runtime ranges. `platform` accepts a host triplet or equivalent tags such as `arch=aarch64,os=macos`. Host lookups compare shared indexed tags and apply minimum OS and libstdc++ versions. A partial tag query without both architecture and OS requires the specified fields. Artifact entries describe static publisher declarations. Local resolver, install, precompile, load, and test observations retain their own environment and states. MCP `get_release` accepts the same options.
- The release's `/dependents` page and JSON endpoint show one non-yanked downstream release per package in the same registry. Each row includes UUID-matched declared bounds that admit the selected dependency version. Filter by an exact qualified `symbol` to see indexed static uses with downstream trees and source lines. `tree` guards a permalink against a changed registration. Follow `next_url` for JSON pagination. The MCP equivalent is `get_release_dependents`.
- MCP `get_example` accepts a package UUID for current documentation. Supply `registry` and `version` together for a release's documented example. An optional `tree` pins that release coordinate. Execution receipts remain in the release evidence.
- `/api/v1/catalog.jsonl.gz` and `/api/v1/catalog.sha256` serve the prepared bulk snapshot.
- `/api/v1/snapshots/:id` describes a retained snapshot and its delta, when available. The ID is the compressed catalog SHA-256.
- `/changes` lists publisher releases. `/observations` lists archive, mirror, registry, and measured runtime observations. Both routes accept `uuid` and support HTML, JSON, and Atom. Add `snapshot` alongside `uuid` to read the package history attached to a retained snapshot that includes a feed index.
- `/sitemap.xml` and `/llms.txt` point automated readers to canonical pages and data.

See [the source audit](docs/AUDIT.md) and [the v3 plan](docs/V3_PLAN.md).

Run `ruby bin/catalog_mcp.rb` as a read-only stdio MCP worker while the preview is listening on `127.0.0.1:3777`.

## Sandia preview

Run the loopback preview on port 3777 from a verified Git revision using Rails production mode and Sprockets precompiled assets. Build the release in a new Sandia directory so rebuilds leave the running preview's files available. The preview reads the existing Sandia catalog database and snapshots. The scheduled importer still runs from the canonical checkout.

```sh
. bin/dev_env.sh
python3 bin/stage_preview.py "$(git rev-parse HEAD)" 3778
```

The staging script builds Tailwind and precompiles Sprockets in separate production invocations. It starts the candidate on the isolated port, verifies native routes, and requests the CSS and JavaScript named in the manifest. Use an unused loopback port for staging. Keep the preceding release available for rollback.

The laptop's `org.juliapackages.sandia-preview` LaunchAgent supervises port 3777 through the deployed copy of `bin/preview_launch.py`. To promote a verified release, atomically replace `maintenance/preview-active-revision` under the Sandia data root with its full commit ID. Gracefully stop the preview Puma process recorded in `maintenance/preview-3777.pid`. The LaunchAgent starts the selected release and keeps the existing data path and loopback URL.
