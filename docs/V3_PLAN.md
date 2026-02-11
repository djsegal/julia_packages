# JuliaPackages 3.0

JuliaPackages should answer four questions from one package page. What does it do, how do I install and use it, will this release work in my environment, and is it maintained? Every verified public Julia package earns a page. Keep registered, verified unregistered, legacy, and unverified discovery states explicit. Browsing and the API are anonymous. Defer sign-in until saved lists or moderated corrections earn the account and maintenance cost.

## Catalog and provenance

Key registered records by Julia UUID. Verify unregistered identity from a public `Project.toml` or comparable legacy evidence. Keep forge, namespace, repository ID, and subdirectory separately. Multiple packages can share a repository and multiple registries can refer to one UUID. Preserve aliases and existing slugs. Distinguish an unavailable repository from a package with no current activity.

Registry snapshots provide all version records, yanks, tree hashes, dependency UUIDs, weak dependencies, and compatibility ranges. Forge observations provide descriptions, documentation pointers, license, stars or equivalents, archive state, and independent push and release dates. Record timestamp, origin, revision, and missing/error state. Compute downloads from the Julia package-server aggregates where available. Always name the metric and window. Derive forward and reverse dependency links for a selected version.

## Acquisition and labeling

1. Preserve prior history and boot both canonical repos on stable toolchains.
2. Ingest pinned General and verified public registry snapshots. Add forge discovery across GitHub, GitLab, Codeberg, and public specialist hosts. Split capped searches and record each scope and uncovered range. Confirm candidate identity before inclusion. Keep read-only API fetches rate limited, restartable, and cached on Sandia.
3. Enrich package records from exact source paths and revisions. Store raw README and host data on Sandia. Redistribute upstream material only under applicable terms.
4. Adopt a hierarchical, multi-label taxonomy informed by curated Julia.jl headings, real current package evidence, and historical prediction errors. Use a package's own purpose, documentation, and dependencies to choose every supported label. Keep source excerpts or precise locators, evidence revision, confidence, rationale, and review state. A dependency by itself does not prove a package's purpose. Unreviewed and insufficient-evidence states must remain visible. Evaluate evidence-based judgments on a frozen sample of old curated labels excluded from tuning and report exact, per-label, and disagreement counts.
5. Export a versioned snapshot with counts by discovery source, host and registration state, and unresolved errors. Rails and Julia consume the same data contract.

## Site and API

Keep the existing fast, server-rendered category, search, package, and owner flows. Use Tailwind Plus application list, filter and detail patterns with the Julia identity. Adopt Tailwind CSS 4. Use readable links, accessible navigation, package anchors, and ordinary pagination that works without JavaScript.

Put install commands, documented examples, docs, versions and compatibility, dependency links, and measured maintenance signals on package pages. Port Observer's version and release distinctions, package graphs, organizations, contribution context, and activity history in that order. Keep notebook usage links where repos supply them. Defer code search and interactive graph exploration until they have a defined source and performance budget.

Publish canonical package URLs and SoftwareSourceCode JSON-LD. Serve a generated sitemap, `llms.txt`, a paginated JSON API, and checksummed machine-readable bulk releases. Keep HTML and API field meanings aligned. Draft the public surfaces privately and gate outward release on owner authorization.

## Mirror and build census

First total forge-reported disk sizes over unique registered repositories and record missing host coverage. Then compare a stratified sample of actual bare Git sizes to the reported data. Start the bulk mirror only after Sandia has `SPACE_READY` and measured headroom covers the mirror, isolated build data, and the 50 GB reserve.

Resolve packages in independent environments on one pinned Julia version and report resolution, installation, precompilation, load and load time separately. Record Julia version, platform, package version, cache mode, and failure class. Cap machine-wide Julia processes at two. Use machine isolation for executing third-party source. Surface verified install recipes and failure categories on package pages. Later uses include compatibility regressions, representative precompile profiles, and slow-load triage.

### Private milestone status

The Rails and Julia development builds, registered census, evidence-bearing labels, and crawl surfaces are operational on Sandia. Broad forge discovery, per-package review, repository and README coverage, and build results still determine when to call the catalog v3.0.

The mirror and build census enter the first eligible Sandia maintenance window after `SPACE_READY` appears and the measured remaining write budget fits. Run the mirror on a pinned census with `bin/mirror_repositories.py`. Use the measured available bytes and budget separately for Git history and fresh package depots. The build census follows in isolated processes with one independent environment per package. Keep the queue paused when the marker, footprint, or execution environment is unavailable.

## Design sources for the final-form pass

The catalog uses the Julia mark, Inter-compatible system typography, neutral panels, and indigo actions. Use the same focus treatment and status colors across search, documentation, and data. Maintain server-rendered links and forms. The local Tailwind Plus assets are implementation references under their license.

| Surface | Chosen source patterns | JuliaPackages implementation |
| --- | --- | --- |
| Home | Marketing hero and Oatmeal's focused product introduction. Radiant and Salient provide alternate search-first compositions. | Use the search box and current catalog coverage as primary content. Keep rankings subordinate to discovery. |
| Search and package lists | Application UI stacked lists, filter forms, and tables. Ecommerce provides models for facets and result counts. Catalyst provides consistent field, button, and selection states. | Keep queries and filters shareable. Lead with package purpose, registration, and activity. |
| Package details and API documentation | Syntax and Protocol documentation structure. Application UI description lists and the earlier Figma hierarchy support the metadata display. | Put install and package identity first. Use section links for versions, README, repository activity, and dependencies. |
| Topics and namespaces | Application UI grid lists, Catalyst navigation, and Spotlight's compact profile layouts. | Show evidence-backed topic counts and repository ownership. Make category and author links ordinary destinations. |
| Activity, releases, and coverage | Commit's release chronology and Transmit's dated feed. Compass and Keynote supplied alternate date-based grouping patterns. | Expose measured series and provenance with a table or accessible count summary. |
| Supporting information | Pocket and Primer's practical usage sequences, Studio's editorial hierarchy, and Inter from the original Tailwind configuration. | Keep operational help concise and use the same search and navigation layout. |

The archive review included all 17 Tailwind Plus ZIPs and the 2021 Figma kit's embedded preview and component names. The current landing uses a documentation-style package header and Application UI-style topic lists. The full visual pass follows completion of package-purpose labeling.
