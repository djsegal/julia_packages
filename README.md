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
- `/api/v1/releases/:uuid/:registry/:version` identifies a specific registry release and tree and returns matching citation and advisory evidence when available.
- `/api/v1/catalog.jsonl.gz` and `/api/v1/catalog.sha256` serve the prepared bulk snapshot.
- `/api/v1/snapshots/:id` describes a retained snapshot and its delta, when available. The ID is the compressed catalog SHA-256.
- `/sitemap.xml` and `/llms.txt` point automated readers to canonical pages and data.

See [the source audit](docs/AUDIT.md) and [the v3 plan](docs/V3_PLAN.md).

Run `ruby bin/catalog_mcp.rb` as a read-only stdio MCP worker while the preview is listening on `127.0.0.1:3777`.
