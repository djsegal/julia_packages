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
- `/api/v1/search`, `/api/v1/evidence`, and `/api/v1/compare` serve package search, pinned passages, and comparison.
- Package search applies topic and registration filters before ranking distinct release-evidence UUIDs. `depth=shallow` restricts the package search to names and descriptions. Evidence search separately accepts `scope` and an explicit `version`.
- A release passage supplies an internal `url`, registry, version, tree, blob, and source span. Its `source` is set for a matched public commit file or a proven public archive retrieval. A shipped manual anchor supplies the Julia runtime version, the shipped library version, and any documented overload anchors. Implementation links require a separate source proof.
- The coverage endpoint reports dated search corpus counts. Bulk JSONL includes stdlib manual anchors and reviewed package metadata. Retrieve passage text through the evidence API.
- `/api/v1/releases/:uuid/:registry/:version` identifies a specific registry release and tree and returns matching citation and advisory evidence when available.
- Pass `compare_version` to compare with another release in the same registry. `tree` and `compare_tree` pin both sides. `julia_version` checks registry runtime ranges. `platform` looks for an exact indexed triplet or explicit tags such as `arch=aarch64,os=macos`. Artifact entries describe declarations. Local resolver, install, precompile, load, and test observations retain their own environment and states. MCP `get_release` accepts the same options.
- The release's `/dependents` page and JSON endpoint show one non-yanked downstream release per package in the same registry. Each row includes UUID-matched declared bounds that admit the selected dependency version. Filter by an exact qualified `symbol` to see indexed static uses with downstream trees and source lines. `tree` guards a permalink against a changed registration. Follow `next_url` for JSON pagination. The MCP equivalent is `get_release_dependents`.
- `/api/v1/catalog.jsonl.gz` and `/api/v1/catalog.sha256` serve the prepared bulk snapshot.
- `/api/v1/snapshots/:id` describes a retained snapshot and its delta, when available. The ID is the compressed catalog SHA-256.
- `/sitemap.xml` and `/llms.txt` point automated readers to canonical pages and data.

See [the source audit](docs/AUDIT.md) and [the v3 plan](docs/V3_PLAN.md).

Run `ruby bin/catalog_mcp.rb` as a read-only stdio MCP worker while the preview is listening on `127.0.0.1:3777`.

## Sandia preview

Run the loopback preview on port 3777 from a verified Git revision using Rails production mode and Sprockets precompiled assets. Build the release in a new Sandia directory so rebuilds leave the running preview's files available. The preview reads the existing Sandia catalog database and snapshots. The scheduled importer still runs from the canonical checkout.

```sh
. bin/dev_env.sh
revision=$(git rev-parse HEAD)
release="$JULIAPACKAGES_DATA/preview-releases/$revision"
mkdir -p "$release"
git archive "$revision" | tar -xf - -C "$release"
cd "$release"
npm ci --offline
npm run build
npm_config_offline=true SKIP_JS_BUILD=1 RAILS_ENV=production SECRET_KEY_BASE_DUMMY=1 bundle exec rails tailwindcss:build assets:precompile
export DATABASE_URL="postgresql:///julia_packages_development?host=$JULIAPACKAGES_PG_SOCKET&username=$(id -un)"
export JULIAPACKAGES_ORIGIN=http://127.0.0.1:3777
export JULIAPACKAGES_JULIA_ROOT=${JULIAPACKAGES_JULIA_ROOT}
PIDFILE="$release/tmp/preview.pid" RAILS_ENV=production RAILS_LOG_LEVEL=info SECRET_KEY_BASE_DUMMY=1 bundle exec puma -b tcp://127.0.0.1:3777
```

Verify a new release on loopback port 3778 before switching 3777. Start the canonical development checkout on 3778 when editing against the preview database. Keep the preceding release available for rollback.

The laptop's `org.juliapackages.sandia-preview` LaunchAgent supervises port 3777 through the deployed copy of `bin/preview_launch.py`. To promote a verified release, atomically replace `maintenance/preview-active-revision` under the Sandia data root with its full commit ID. Gracefully stop the preview Puma process recorded in `maintenance/preview-3777.pid`. The LaunchAgent starts the selected release and keeps the existing data path and loopback URL.
