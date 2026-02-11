# JuliaPackages source audit

December 10, 2026. Scope covers the two canonical checkouts, owner repositories, and predecessor archives. Authenticated owner enumeration returned 315 repositories, including private repositories and forks. The screen used names, descriptions, homepages, and scoped README searches. Owner inventory, inspected source snapshots, commit summaries, and issue responses are retained under the Sandia data root. A private development repository is a destination, so its empty initial tree has no product features to recover.

## Canonical sources

| Source | Evidence and current behavior | Disposition |
| --- | --- | --- |
| [julia_packages](https://github.com/djsegal/julia_packages) | Rails 6, PostgreSQL, Webpacker, and Tailwind 1. Routes serve package search, category and owner pages, suggestions, and trends. `Package` supplies shallow and deep PostgreSQL search, explicit reverse dependencies, and friendly IDs. The schema models packages, owners, cached README HTML, labels, and dependency edges. Seeds derive identity from package names and assume GitHub. Stale scaffold tests still call removed CRUD routes. A checked-in static sitemap drifts from data. Public and local main both resolve to `1528dfea`. | Keep search, readable URLs, category and dependency browsing, and suggestions. Replace destructive snapshot refresh, add UUID and source identity, sanitize ingestion, and generate crawl surfaces from catalog records. |
| [JuliaPackages.jl](https://github.com/djsegal/JuliaPackages.jl) | Public main is `24dfb86d`. Local `e1b30706` adds historical experiment recovery. Seven CSV files record registry, historical categories, GitHub paths, trends, and package records. `__init__` combines and rewrites CSVs, can hit GitHub, and expects the calling directory to hold `data`. Crawler builds GitHub paths from guessed names. The current module loads ML and API libraries even for consumers reading snapshots. The 2024 categorization pipeline and notebook recipes are recoverable. | Preserve four exported datasets as read-only compatibility snapshots. Give current registry/catalog and label evidence separate explicit interfaces. Preserve historical refresh and classifier source for provenance. |
| [julia_observer](https://github.com/djsegal/julia_observer) | Hosted and archived Git tip `a80d1f1`. Its schema separates repository, release, version, downloads, contributors, organizations, subscriptions, and news. Sites and jobs handle stars, forks, issues, dates, package dependencies, news windows, autocomplete, and source-backed landing pages. GitHub, METADATA, Reddit, Stack Overflow, and Discourse power different feeds. Workers share writable caches and a broken worker can take down the website. Scaffold routes expose broad writes. | Port release history, version compatibility, reverse dependencies, stats and freshness history, organization attribution, and accessible anchor links. Replace coupled workers with immutable staged snapshots. Retire scaffold writes, automated email, and generic news aggregation. |

The Rails issue queue specifically identifies freshness and omissions (#261, #259), docs and repository targeting (#260, #258, #256), archive dating (#255), persistent search scope and exclusion (#257, #248), and non-destructive refresh and sitemap work (#141, #140). Observer's queue cites omissions and stale targets (#176, #170, #168, #164), worker failure (#45), accessibility and anchor links (#57, #51), code search, notebook display, and history plots (#61, #62, #63, #77). The two data and taxonomy repositories had zero open issues at inspection.

## Related sources and predecessor copies

| Source | Evidence and disposition |
| --- | --- |
| [PackageClassifier.jl](https://github.com/djsegal/PackageClassifier.jl) | `3977fc4`. `pull_general.jl`, `pull_decibans.jl`, `combine_datasets.jl`, and the classifier notebook turn curated headings and package text into training rows. The JuliaPackages data pipeline already carries descendants of this workflow. Preserve examples and label provenance. Treat old predictions as suggestions and judge current evidence before assigning a public label. |
| [Julia.jl fork](https://github.com/djsegal/Julia.jl) | `79981c5`. Markdown discipline files supply headings, descriptions, links, and historical package membership. Entries include resources and Julia 0.x packages. Use as historic reference and holdout evidence. The list includes ODbL and AGPLv3 terms. Keep the upstream snapshot separate from the independently authored taxonomy and review redistribution obligations. |
| [julia-dash](https://github.com/djsegal/julia-dash) | `648bf4f`. Binder notebook and configuration demonstrate interactive Julia charts. Open #1 concerns unused Roboto. Keep as an example for accessible download and ecosystem trend charts. Retire Binder as a runtime dependency. |
| [METADATA.jl fork](https://github.com/djsegal/METADATA.jl) | Julia 0.x register with package URLs and historical per-version requirements. Current registration comes from TOML registries. Keep as a historical discovery source with an explicit legacy status. |
| [Boot.jl](https://github.com/djsegal/Boot.jl), [Numerics.jl](https://github.com/djsegal/Numerics.jl) | Boot loads nested Julia source with ordering and retries. Its issues cover partial loads, warnings, Revise, and multiline parsing. Numerics bundles and reexports numerical packages. Keep both as catalog and build-census cases. Neither owns a discovery feed. |
| [Julia website forks](https://github.com/djsegal/www.julialang.org) | `julialang.github.com` and `www.julialang.org` are site forks and navigation context. Keep current community source links as cross-references. Retire the forks as migration inputs. |
| Sandia Observer Rails archive | Archive checkout holds the hosted Observer tip and a dirty recovered tree with many mode differences and omissions. Preserve as read-only history. The source and archive differences are listed below. |
| Sandia phone and Desktop collection 08 | The phone Git tip `98a1d52` starts a PhoneGap app. Desktop 08 holds the Cordova configuration and development notes. Port responsive narrow-screen discovery to Rails and retire native wrappers and vendored platforms. |
| Sandia Desktop collection 21 | The JuliaObserver.jl proposal is an outreach note about building a new Observer. It records intent and supplies no migration code or schema. Preserve as history. |

The modern catalog should retain Observer's searchable subject groups, package and owner history, maintainer and contribution context, deep links, and measured trends. Notebook links and code search depend on having a reliable catalog and safe indexing. Subscriptions require a separate release decision because they create an outward messaging surface.

## Additional archive comparison

[Julz.jl](https://github.com/djsegal/Julz.jl) at `40ae62d` is an opinionated package-development framework with boot loading, initializers, a `REQUIRE`-era dependency file, and generated documentation. Seven issues remain open. It supplies package-development workflow examples and no discovery feed. Retain the package as historical catalog content. Keep its boot loaders and framework out of the web runtime.

The archived Observer Rails worktree shows 73 content-different or missing paths after ignoring executable-mode changes. The aggregate diff has 115 added and 392 removed lines. Hosted history and the local Git history retain the application source. The Cordova archive and proposal remain read-only. The table below accounts for every changed Rails path.

## Observer product dispositions

The hosted source is pinned at `a80d1f1e73c1ad369729343952af8ac866be8751`. The hosted archive has 1,083 files, all byte-identical to their blobs in the archived Git tip. The app combines package discovery and presentation with Rails-scaffold administration. The source paths below identify the user behavior and the stored data behind it.

| Behavior and source | Mechanism and data | JuliaPackages disposition |
| --- | --- | --- |
| Package identity, owner, and repository links. `app/models/{package,repository,user,organization,bot}.rb` and `lib/tasks/{metadata,scour,github}.rake`. | Name-based records from Julia METADATA directories or GitHub search. Repository URL and owner use separate tables. Organization, person, and bot use a polymorphic owner ID. | Supersede with UUIDs, registry identities, repository and subdirectory coordinates, forge namespace attribution, and owner pages. The current directory combines organizations and other namespaces. |
| Search, autocomplete, and sorting. `app/controllers/searches_controller.rb`, `app/jobs/package_sorter_job.rb`, `public/javascripts/autocomplete-rails.js`. | PostgreSQL name and text scopes feed autocomplete and search. Scope can be restricted by category, ownership, or a dependency edge. Cookies hold sort, star and date cutoffs, and whether to show unregistered packages. | Supersede with server-rendered search, query-string filters, stable detail URLs, and dependency scopes. Retire the separate autocomplete controller and brittle cached suggestion path. |
| Unregistered candidates. `lib/tasks/scour.rake` and `app/jobs/scour_job.rb`. | Splits GitHub creation dates at the result cap and rescans recently pushed repositories. Matches Julia language and `.jl` in name, removes registered directory names and names containing separator characters, and caches clone URLs as YAML. | Supersede with split public searches, Project.toml UUID verification, and module source checks for code-search additions. UUID deduplication retains valid names and subpackages that the old directory filter would lose. |
| Categories and topics. `app/models/{category,label}.rb` and `lib/tasks/decibans.rake`. | Category-to-package joins derived from curated topics. | Supersede with evidence-bearing subject and subcategory pairs and their browse pages. |
| README and source documentation. `app/views/layouts/_readme.html.erb`, `config/initializers/redcarpet.rb`, and `lib/tasks/github.rake`. | Saves README and markup type in the package row, renders repository Markdown or RST, and links a homepage. | Supersede with revision-pinned README evidence, sanitized HTML, and documentation and source links. |
| Install commands. `app/views/packages/show.html.erb`. | Emits legacy `Pkg.add` or `Pkg.clone` from package name or repository URL. Desktop clipboard handler copies the command. | Supersede with UUID-qualified installs, registry and subdirectory support, and version-pinned commands for successful build observations. |
| Registry versions and Julia runtime releases. `app/models/{version,release}.rb`, `app/views/packages/_versions.html.erb`, `lib/tasks/{metadata,scour}.rake`. | METADATA version directories supply version numbers and source SHA-1 values. GitHub's Julia runtime release feed supplies tags and publication times for display. | Supersede package versions with each registry's release and yanked state, Julia compatibility and source trees. Retire the separate Julia runtime release scaffold. The Julia release site owns the runtime's full release history. |
| Forward and reverse dependencies. `app/views/packages/_require.html.erb`, `lib/tasks/require.rake`. | Parses REQUIRE into direct and computed transitive relationships with an `is_shallow` flag. | Supersede with latest non-yanked registry version direct UUID edges and reverse lookup. Retire precomputed transitive fan-out. |
| Package maintenance summary. `app/views/packages/{_counter,_dater}.html.erb` and `lib/tasks/github.rake`. | Snapshot counts for forks, stars, open issues and contributors plus created, updated, pushed and recent activity timestamps. | Supersede with source-backed stars, push date, archive status, build checks and package-server usage. There is no uniform cross-forge issue, fork, or contributor count. |
| Commit history. `app/views/packages/_activity.html.erb`, `app/models/activity.rb`, `lib/tasks/github.rake`. | Downloads GitHub commit activity and stores weekly counts plus a recent total. The package page graphs the series. | Port weekly commit counts from verified local bare mirrors. The package page and API expose twelve complete UTC weeks of default-branch history with the commit and observation date. |
| Contributor directory. `app/models/{contribution,user,profile,info}.rb`, `app/views/packages/show.html.erb`, `app/controllers/users_controller.rb`. | GitHub contributor API powers avatar grid and scores. Owner profiles store GitHub nicknames, company, location, bio, website and social metrics. | Retire copied personal profiles and contributor scoring. Repository and owner links take readers to the source with current contributor attribution. |
| Trends. `app/controllers/trendings_controller.rb`, `app/models/trending_*_news_item.rb`, `lib/tasks/news.rake`. | Daily, weekly and monthly feed subscriptions store ordered names linked to packages. | Supersede with most-requested packages based on the dated 30-day Julia package-server window. |
| Other news. `app/models/{news_item,feed,subscription,reference}.rb`, `lib/tasks/news.rake`. | Reddit, Discourse, GitHub and Stack Overflow ingest rows with titles, positions, types, targets and links. | Retire generic community feeds. Focus the index on finding and evaluating packages. |
| Portable package export and machine surfaces. `lib/tasks/downloads.rake`, `app/views/packages/*.jbuilder`, `config/sitemap.rb`. | Registered names, descriptions and category strings go into zipped XLS. Rails scaffold exposes per-resource JSON. A scheduled sitemap feeds crawlers. | Supersede with checksummed bulk JSONL, a UUID-keyed read API, generated sitemap and `llms.txt`. |
| Background maintenance and operations. `app/jobs/*`, `lib/tasks/{job,cache,crawl,db}.rake`, `config/schedule.rb`. | Rails workers repeatedly populated writable GitHub and METADATA caches, promoted batch markers, sent log mail, and did cleanup and sitemap regeneration. | Supersede with separate Sandia acquisition, mirror and build workers, immutable snapshots, atomic receipts, and local logs. Retire email delivery and the web-facing log console. |
| Scaffold administration and tracking. `config/routes.rb`, `app/controllers/*`, `app/models/{visit,ahoy/event,dummy,batch}.rb`. | Broad CRUD over catalog internals, batch tracking, and detailed Ahoy visits. | Retire catalog CRUD and the old tracking schema. JuliaPackages provides read routes, catalog import, and local category suggestions. |
| Mobile, navigation and sharing. `app/views/layouts/*`, `app/assets/*`, and the PhoneGap trees. | Bootstrap panels, mobile sidebars, modal filters, and desktop-only copy and social actions. The phone wrapper contains the Cordova starter and app identity assets. | Supersede with responsive server-rendered HTML, local navigation, and stable canonical links. Retire social posting helpers, old generated platform files, and native wrappers. |

The PhoneGap Git tip has 80 tracked files. Desktop collection 08 matches 76 of them byte for byte. It changes `www/index.html` and omits the PhoneGap Build marker and two iOS 72-pixel icons. The extra files are local Git and generated platform or plugin files. The Desktop version adds a Cordova device-ready handler that redirects the user to the hosted Observer site. The responsive Rails site replaces that wrapper behavior. The archive's config, starter JavaScript, sample tests, images, and platform outputs supply no separate catalog data or service. Keep the Desktop collection 21 proposal as historical correspondence.

### Rails archive differences

| Path | Archive change | Disposition |
| --- | --- | --- |
| `Gemfile` | Rails pin and formatting changes. | Supersede with the current Rails Gemfile. |
| `Gemfile.lock` | Different Rails 5 dependency resolutions. | Supersede with the current dependency lock. |
| `Rakefile` | Rails task loader absent. | Supersede with the current Rakefile and external data workers. |
| `app/assets/images/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `app/assets/javascripts/activities.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/batches.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/blurbs.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/bots.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/categories.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/channels/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `app/assets/javascripts/contributions.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/counters.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/daters.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/dependencies.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/discourse_news_items.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/downloads.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/dummies.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/errors.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/github_news_items.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/infos.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/labels.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/logs.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/models.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/news_items.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/organizations.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/packages.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/profiles.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/reddit_news_items.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/references.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/releases.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/repositories.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/searches.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/settings.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/stack_overflow_news_items.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/statics.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/subscriptions.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/trending_daily_news_items.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/trending_monthly_news_items.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/trending_weekly_news_items.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/trendings.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/users.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/versions.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/javascripts/visits.coffee` | Comment-only CoffeeScript scaffold absent. | Retire. The scaffold implemented no browser behavior. |
| `app/assets/stylesheets/scaffolds.scss` | Generated scaffold stylesheet absent. | Retire with scaffold editing views. |
| `app/channels/application_cable/channel.rb` | Empty Action Cable base channel absent. | Retire because browsing needs no WebSocket channel. |
| `app/channels/application_cable/connection.rb` | Empty Action Cable connection subclass absent. | Retire because browsing needs no WebSocket connection. |
| `app/controllers/concerns/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `app/models/application_record.rb` | Rails model base class absent. | Supersede with the current ApplicationRecord. |
| `app/models/concerns/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `app/views/bots/show.js.erb` | Appends bot-owned package list rows and updates pagination. | Supersede with namespace listings and ordinary pagination. |
| `app/views/errors/index.html.erb` | Empty error template absent. | Supersede with Rails error responses. |
| `app/views/layouts/_mobile_toggle_panel.html.erb` | Adds an asdf placeholder to the mobile sidebar. | Retire the placeholder. Current navigation handles small screens. |
| `app/views/layouts/mailer.text.erb` | Generic text mail layout absent. | Retire with Observer email jobs. |
| `app/views/logs/show.html.erb` | Displays a log cargo field in a preformatted block. | Retire the web log console. Sandia logs stay local. |
| `app/views/organizations/show.js.erb` | Appends organization package rows and replaces pagination controls. | Supersede with namespace listing pagination. |
| `app/views/packages/index.js.erb` | Appends search results and replaces pagination controls. | Supersede with server-rendered package pagination. |
| `config.ru` | Rack boot entry absent. | Supersede with the current Rack entry. |
| `config/initializers/backtrace_silencers.rb` | Generated comments for exception trace filters absent. | Retire the unused template. |
| `config/initializers/cookies_serializer.rb` | Legacy cookie serialization configuration absent. | Supersede with current Rails cookie defaults and URL-based filters. |
| `config/initializers/filter_parameter_logging.rb` | Rails parameter filtering configuration absent. | Supersede with current parameter filtering. |
| `config/initializers/inflections.rb` | Example inflection rules absent. | Retire the unused template. |
| `config/initializers/mime_types.rb` | Example MIME type registration absent. | Retire the unused template. Rails and the API set response types. |
| `config/initializers/wrap_parameters.rb` | Generated JSON parameter wrapping configuration absent. | Retire with writable catalog scaffolds. |
| `lib/assets/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `lib/tasks/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `lib/tasks/require.rake` | Enables tracing for deep dependencies and limits rescue to NoMemoryError. | Supersede with bounded version-specific direct UUID edges. |
| `log/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `public/apple-touch-icon-precomposed.png` | Old precomposed touch icon absent. | Retire the legacy icon and use the JuliaPackages identity. |
| `public/apple-touch-icon.png` | Old Apple touch icon absent. | Retire the legacy icon and use the JuliaPackages identity. |
| `public/favicon.ico` | Old Observer favicon absent. | Supersede with JuliaPackages favicon. |
| `tmp/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `vendor/assets/javascripts/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |
| `vendor/assets/stylesheets/.keep` | Empty directory marker absent. | Retire the placeholder. The current app creates directories it uses. |

### Hosted Observer file dispositions

<details>
<summary>1,083 hosted paths at a80d1f1</summary>

| Path | Role or data | Disposition | Replacement or reason |
| --- | --- | --- | --- |
| `.gitattributes` | Observer project metadata or contributor documentation. | Retire | Preserve with predecessor Git history. |
| `.github/FUNDING.yml` | Observer project metadata or contributor documentation. | Retire | Preserve with predecessor Git history. |
| `.gitignore` | Observer project metadata or contributor documentation. | Retire | Preserve with predecessor Git history. |
| `.rspec` | Observer project metadata or contributor documentation. | Retire | Preserve with predecessor Git history. |
| `CODE_OF_CONDUCT.md` | Observer project metadata or contributor documentation. | Retire | Preserve with predecessor Git history. |
| `CONTRIBUTING.md` | Observer project metadata or contributor documentation. | Retire | Preserve with predecessor Git history. |
| `Gemfile` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `Gemfile.lock` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `LICENSE` | Observer project metadata or contributor documentation. | Retire | Preserve with predecessor Git history. |
| `README.md` | Observer project metadata or contributor documentation. | Retire | Preserve with predecessor Git history. |
| `Rakefile` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `app/assets/config/manifest.js` | Observer browser asset for manifest. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/images/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `app/assets/images/favicon.ico` | Observer browser asset for favicon. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/javascripts/activities.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/application.js.erb` | Observer browser asset for application. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/javascripts/batches.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/blurbs.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/bots.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/cable.js` | Observer browser asset for cable. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/javascripts/categories.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/channels/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `app/assets/javascripts/contributions.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/counters.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/daters.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/dependencies.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/discourse_news_items.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/downloads.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/dummies.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/errors.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/feeds.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/github_news_items.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/infos.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/labels.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/logs.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/models.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/news_items.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/organizations.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/packages.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/profiles.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/reddit_news_items.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/references.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/releases.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/repositories.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/searches.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/settings.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/stack_overflow_news_items.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/statics.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/subscriptions.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/trending_daily_news_items.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/trending_monthly_news_items.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/trending_weekly_news_items.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/trendings.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/users.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/versions.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/javascripts/visits.coffee` | Generated CoffeeScript template with no executable behavior. | Retire | No browser behavior to preserve. |
| `app/assets/stylesheets/activities.scss` | Observer browser asset for activities. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/application.css.scss` | Observer browser asset for application. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/batches.scss` | Observer browser asset for batches. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/blurbs.scss` | Observer browser asset for blurbs. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/bots.scss` | Observer browser asset for bots. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/categories.scss` | Observer browser asset for categories. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/contributions.scss` | Observer browser asset for contributions. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/counters.scss` | Observer browser asset for counters. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/daters.scss` | Observer browser asset for daters. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/dependencies.scss` | Observer browser asset for dependencies. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/discourse_news_items.scss` | Observer browser asset for discourse news items. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/downloads.scss` | Observer browser asset for downloads. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/dummies.scss` | Observer browser asset for dummies. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/emails.css.scss` | Observer browser asset for emails. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/errors.scss` | Observer browser asset for errors. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/feeds.scss` | Observer browser asset for feeds. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/github_news_items.scss` | Observer browser asset for github news items. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/infos.scss` | Observer browser asset for infos. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/labels.scss` | Observer browser asset for labels. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/logs.scss` | Observer browser asset for logs. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/models.scss` | Observer browser asset for models. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/news_items.scss` | Observer browser asset for news items. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/organizations.scss` | Observer browser asset for organizations. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/packages.scss` | Observer browser asset for packages. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/profiles.scss` | Observer browser asset for profiles. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/reddit_news_items.scss` | Observer browser asset for reddit news items. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/references.scss` | Observer browser asset for references. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/releases.scss` | Observer browser asset for releases. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/repositories.scss` | Observer browser asset for repositories. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/scaffolds.scss` | Observer browser asset for scaffolds. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/searches.scss` | Observer browser asset for searches. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/settings.scss` | Observer browser asset for settings. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/stack_overflow_news_items.scss` | Observer browser asset for stack overflow news items. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/statics.scss` | Observer browser asset for statics. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/subscriptions.scss` | Observer browser asset for subscriptions. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/trending_daily_news_items.scss` | Observer browser asset for trending daily news items. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/trending_monthly_news_items.scss` | Observer browser asset for trending monthly news items. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/trending_weekly_news_items.scss` | Observer browser asset for trending weekly news items. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/trendings.scss` | Observer browser asset for trendings. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/users.scss` | Observer browser asset for users. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/versions.scss` | Observer browser asset for versions. | Supersede | Current Tailwind and catalog assets. |
| `app/assets/stylesheets/visits.scss` | Observer browser asset for visits. | Supersede | Current Tailwind and catalog assets. |
| `app/channels/application_cable/channel.rb` | Generated Action Cable class. | Retire | Read-only browsing uses ordinary HTTP. |
| `app/channels/application_cable/connection.rb` | Generated Action Cable class. | Retire | Read-only browsing uses ordinary HTTP. |
| `app/controllers/activities_controller.rb` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/controllers/application_controller.rb` | Shared Observer routing and controller support. | Supersede | Current explicit read routes. |
| `app/controllers/batches_controller.rb` | Active batch markers scoped to imported records. | Supersede | Atomic data snapshots and import transaction. |
| `app/controllers/blurbs_controller.rb` | Global text content stored in cargo. | Retire | Site copy lives in maintained templates. |
| `app/controllers/bots_controller.rb` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/controllers/categories_controller.rb` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/controllers/concerns/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `app/controllers/contributions_controller.rb` | User-to-package links and contribution scores. | Retire | Current contributor attribution stays with the source forge. |
| `app/controllers/counters_controller.rb` | Repository fork, star, issue and contributor counts. | Supersede | Forge observations and build-health fields. |
| `app/controllers/daters_controller.rb` | Created, pushed, updated and touched timestamps. | Supersede | Forge timestamps and dated catalog snapshots. |
| `app/controllers/dependencies_controller.rb` | Direct and transitive legacy REQUIRE edges. | Supersede | Current direct and reverse UUID dependency views. |
| `app/controllers/discourse_news_items_controller.rb` | Discourse links and news positions. | Retire | Community news stays on Discourse. |
| `app/controllers/downloads_controller.rb` | Downloadable spreadsheets and paths. | Supersede | Checksummed JSONL bulk export. |
| `app/controllers/dummies_controller.rb` | Placeholder rows used by the scaffold. | Retire | No catalog data or user behavior. |
| `app/controllers/errors_controller.rb` | Error pages and a catch-all route. | Supersede | Rails status responses. |
| `app/controllers/feeds_controller.rb` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/controllers/github_news_items_controller.rb` | GitHub news links and positions. | Retire | Package source activity supplies relevant repository context. |
| `app/controllers/infos_controller.rb` | Cached user and organization public account metrics. | Retire | Source forge owns social metrics. |
| `app/controllers/labels_controller.rb` | Package-category join rows. | Supersede | Multilabel catalog evidence. |
| `app/controllers/logs_controller.rb` | Stored operations output and log viewing. | Retire | Sandia worker logs stay local. |
| `app/controllers/models_controller.rb` | Scaffolded model inventory. | Retire | No visitor workflow. |
| `app/controllers/news_items_controller.rb` | Typed links, order and target records for news. | Retire | Generic news aggregation falls outside package discovery. |
| `app/controllers/organizations_controller.rb` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/controllers/packages_controller.rb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/controllers/profiles_controller.rb` | Public GitHub nickname, company, location, bio and website. | Retire | Source forge owns personal profiles. |
| `app/controllers/reddit_news_items_controller.rb` | Reddit links and news positions. | Retire | Community news stays on Reddit. |
| `app/controllers/references_controller.rb` | External reference links for feeds. | Retire | Retained links are attached to current catalog evidence. |
| `app/controllers/releases_controller.rb` | Julia runtime tags and publication dates. | Retire | Runtime release history lives on the Julia release site. |
| `app/controllers/repositories_controller.rb` | Package-to-source URL records. | Supersede | Verified source URL, forge and subdirectory. |
| `app/controllers/searches_controller.rb` | Autocomplete and package searches scoped by topic, owner or dependency. | Supersede | Server-rendered filtered search. |
| `app/controllers/settings_controller.rb` | Settings and filter controls. | Supersede | Query parameters for shareable catalog views. |
| `app/controllers/stack_overflow_news_items_controller.rb` | Stack Overflow links and news positions. | Retire | Discussion and support stay on the linked sites. |
| `app/controllers/statics_controller.rb` | About and static product information. | Supersede | Current catalog introduction. |
| `app/controllers/subscriptions_controller.rb` | Feed and news item membership. | Retire | Generic feeds and automatic mail are retired. |
| `app/controllers/trending_daily_news_items_controller.rb` | Ordered daily feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/controllers/trending_monthly_news_items_controller.rb` | Ordered monthly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/controllers/trending_weekly_news_items_controller.rb` | Ordered weekly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/controllers/trendings_controller.rb` | Visitor ranking and period selection. | Supersede | Dated package-server request rankings. |
| `app/controllers/users_controller.rb` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/controllers/versions_controller.rb` | METADATA release numbers and Git SHA-1. | Supersede | Registry releases, yanks, compatibility and source tree hashes. |
| `app/controllers/visits_controller.rb` | Ahoy visitor and session tracking. | Retire | Old tracking data is excluded from the catalog. |
| `app/helpers/activities_helper.rb` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/helpers/application_helper.rb` | Observer presentation helper or scaffold for application helper. | Supersede | Current shared layout and Rails HTML/API views. |
| `app/helpers/batches_helper.rb` | Active batch markers scoped to imported records. | Supersede | Atomic data snapshots and import transaction. |
| `app/helpers/blurbs_helper.rb` | Global text content stored in cargo. | Retire | Site copy lives in maintained templates. |
| `app/helpers/bots_helper.rb` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/helpers/categories_helper.rb` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/helpers/contributions_helper.rb` | User-to-package links and contribution scores. | Retire | Current contributor attribution stays with the source forge. |
| `app/helpers/counters_helper.rb` | Repository fork, star, issue and contributor counts. | Supersede | Forge observations and build-health fields. |
| `app/helpers/daters_helper.rb` | Created, pushed, updated and touched timestamps. | Supersede | Forge timestamps and dated catalog snapshots. |
| `app/helpers/dependencies_helper.rb` | Direct and transitive legacy REQUIRE edges. | Supersede | Current direct and reverse UUID dependency views. |
| `app/helpers/discourse_news_items_helper.rb` | Discourse links and news positions. | Retire | Community news stays on Discourse. |
| `app/helpers/downloads_helper.rb` | Downloadable spreadsheets and paths. | Supersede | Checksummed JSONL bulk export. |
| `app/helpers/dummies_helper.rb` | Placeholder rows used by the scaffold. | Retire | No catalog data or user behavior. |
| `app/helpers/errors_helper.rb` | Error pages and a catch-all route. | Supersede | Rails status responses. |
| `app/helpers/feeds_helper.rb` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/helpers/github_news_items_helper.rb` | GitHub news links and positions. | Retire | Package source activity supplies relevant repository context. |
| `app/helpers/infos_helper.rb` | Cached user and organization public account metrics. | Retire | Source forge owns social metrics. |
| `app/helpers/labels_helper.rb` | Package-category join rows. | Supersede | Multilabel catalog evidence. |
| `app/helpers/logs_helper.rb` | Stored operations output and log viewing. | Retire | Sandia worker logs stay local. |
| `app/helpers/models_helper.rb` | Scaffolded model inventory. | Retire | No visitor workflow. |
| `app/helpers/news_items_helper.rb` | Typed links, order and target records for news. | Retire | Generic news aggregation falls outside package discovery. |
| `app/helpers/organizations_helper.rb` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/helpers/packages_helper.rb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/helpers/profiles_helper.rb` | Public GitHub nickname, company, location, bio and website. | Retire | Source forge owns personal profiles. |
| `app/helpers/reddit_news_items_helper.rb` | Reddit links and news positions. | Retire | Community news stays on Reddit. |
| `app/helpers/references_helper.rb` | External reference links for feeds. | Retire | Retained links are attached to current catalog evidence. |
| `app/helpers/releases_helper.rb` | Julia runtime tags and publication dates. | Retire | Runtime release history lives on the Julia release site. |
| `app/helpers/repositories_helper.rb` | Package-to-source URL records. | Supersede | Verified source URL, forge and subdirectory. |
| `app/helpers/searches_helper.rb` | Autocomplete and package searches scoped by topic, owner or dependency. | Supersede | Server-rendered filtered search. |
| `app/helpers/settings_helper.rb` | Settings and filter controls. | Supersede | Query parameters for shareable catalog views. |
| `app/helpers/stack_overflow_news_items_helper.rb` | Stack Overflow links and news positions. | Retire | Discussion and support stay on the linked sites. |
| `app/helpers/statics_helper.rb` | About and static product information. | Supersede | Current catalog introduction. |
| `app/helpers/subscriptions_helper.rb` | Feed and news item membership. | Retire | Generic feeds and automatic mail are retired. |
| `app/helpers/trending_daily_news_items_helper.rb` | Ordered daily feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/helpers/trending_monthly_news_items_helper.rb` | Ordered monthly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/helpers/trending_weekly_news_items_helper.rb` | Ordered weekly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/helpers/trendings_helper.rb` | Visitor ranking and period selection. | Supersede | Dated package-server request rankings. |
| `app/helpers/users_helper.rb` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/helpers/versions_helper.rb` | METADATA release numbers and Git SHA-1. | Supersede | Registry releases, yanks, compatibility and source tree hashes. |
| `app/helpers/visits_helper.rb` | Ahoy visitor and session tracking. | Retire | Old tracking data is excluded from the catalog. |
| `app/jobs/application_job.rb` | Base class shared by Rails jobs. | Supersede | Separate local workers. |
| `app/jobs/boot_job.rb` | Bootstraps Observer data jobs and caches. | Supersede | Pinned registry and catalog pipeline. |
| `app/jobs/clean_job.rb` | Cleans expired Observer data and old batches. | Supersede | Sandia cache management and disk guard. |
| `app/jobs/download_job.rb` | Acquires source data through Observer Rake tasks. | Supersede | Standalone forge and package-server collectors. |
| `app/jobs/expand_job.rb` | Expands data and relationships through Rake. | Supersede | Pinned registry parser and dependency selection. |
| `app/jobs/julia_job.rb` | Shared worker runtime configuration. | Supersede | Local process and environment setup. |
| `app/jobs/log_job.rb` | Runs application log reporting. | Retire | Worker logs remain on Sandia. |
| `app/jobs/package_sorter_job.rb` | Builds filtered package scope and sorting for visitor views. | Supersede | Rails catalog filters and pagination. |
| `app/jobs/scour_job.rb` | Expires old candidates and starts nonregistry discovery. | Supersede | Cached forge discovery with UUID verification. |
| `app/jobs/update_job.rb` | Updates application tables from local caches. | Supersede | CatalogImport transaction. |
| `app/mailers/application_mailer.rb` | Sends or renders maintenance and error email. | Retire | Diagnostics stay in local logs. |
| `app/mailers/cron_log_mailer.rb` | Sends or renders maintenance and error email. | Retire | Diagnostics stay in local logs. |
| `app/mailers/debug_log_mailer.rb` | Sends or renders maintenance and error email. | Retire | Diagnostics stay in local logs. |
| `app/mailers/error_log_mailer.rb` | Sends or renders maintenance and error email. | Retire | Diagnostics stay in local logs. |
| `app/models/activity.rb` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/models/ahoy/event.rb` | Shared model infrastructure for event. | Supersede | Current models and explicit import logic. |
| `app/models/application_record.rb` | Shared model infrastructure for application record. | Supersede | Current models and explicit import logic. |
| `app/models/batch.rb` | Shared model infrastructure for batch. | Supersede | Current models and explicit import logic. |
| `app/models/blurb.rb` | Global text content stored in cargo. | Retire | Site copy lives in maintained templates. |
| `app/models/bot.rb` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/models/category.rb` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/models/concerns/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `app/models/concerns/batchable.rb` | Shared model infrastructure for batchable. | Supersede | Current models and explicit import logic. |
| `app/models/concerns/countable.rb` | Shared model infrastructure for countable. | Supersede | Current models and explicit import logic. |
| `app/models/concerns/ownable.rb` | Shared model infrastructure for ownable. | Supersede | Current models and explicit import logic. |
| `app/models/contribution.rb` | User-to-package links and contribution scores. | Retire | Current contributor attribution stays with the source forge. |
| `app/models/counter.rb` | Repository fork, star, issue and contributor counts. | Supersede | Forge observations and build-health fields. |
| `app/models/dater.rb` | Created, pushed, updated and touched timestamps. | Supersede | Forge timestamps and dated catalog snapshots. |
| `app/models/dependency.rb` | Direct and transitive legacy REQUIRE edges. | Supersede | Current direct and reverse UUID dependency views. |
| `app/models/discourse_news_item.rb` | Discourse links and news positions. | Retire | Community news stays on Discourse. |
| `app/models/download.rb` | Downloadable spreadsheets and paths. | Supersede | Checksummed JSONL bulk export. |
| `app/models/dummy.rb` | Placeholder rows used by the scaffold. | Retire | No catalog data or user behavior. |
| `app/models/feed.rb` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/models/github_news_item.rb` | GitHub news links and positions. | Retire | Package source activity supplies relevant repository context. |
| `app/models/info.rb` | Cached user and organization public account metrics. | Retire | Source forge owns social metrics. |
| `app/models/label.rb` | Package-category join rows. | Supersede | Multilabel catalog evidence. |
| `app/models/news_item.rb` | Typed links, order and target records for news. | Retire | Generic news aggregation falls outside package discovery. |
| `app/models/organization.rb` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/models/package.rb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/models/profile.rb` | Public GitHub nickname, company, location, bio and website. | Retire | Source forge owns personal profiles. |
| `app/models/reddit_news_item.rb` | Reddit links and news positions. | Retire | Community news stays on Reddit. |
| `app/models/reference.rb` | External reference links for feeds. | Retire | Retained links are attached to current catalog evidence. |
| `app/models/release.rb` | Julia runtime tags and publication dates. | Retire | Runtime release history lives on the Julia release site. |
| `app/models/repository.rb` | Package-to-source URL records. | Supersede | Verified source URL, forge and subdirectory. |
| `app/models/stack_overflow_news_item.rb` | Stack Overflow links and news positions. | Retire | Discussion and support stay on the linked sites. |
| `app/models/subscription.rb` | Feed and news item membership. | Retire | Generic feeds and automatic mail are retired. |
| `app/models/trending_daily_news_item.rb` | Ordered daily feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/models/trending_monthly_news_item.rb` | Ordered monthly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/models/trending_weekly_news_item.rb` | Ordered weekly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/models/user.rb` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/models/version.rb` | METADATA release numbers and Git SHA-1. | Supersede | Registry releases, yanks, compatibility and source tree hashes. |
| `app/models/visit.rb` | Ahoy visitor and session tracking. | Retire | Old tracking data is excluded from the catalog. |
| `app/views/activities/_activity.json.jbuilder` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/views/activities/_form.html.erb` | Scaffold editing UI. Weekly commits and recent commit count. | Retire | Catalog data comes from controlled imports. |
| `app/views/activities/edit.html.erb` | Scaffold editing UI. Weekly commits and recent commit count. | Retire | Catalog data comes from controlled imports. |
| `app/views/activities/index.html.erb` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/views/activities/index.json.jbuilder` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/views/activities/new.html.erb` | Scaffold editing UI. Weekly commits and recent commit count. | Retire | Catalog data comes from controlled imports. |
| `app/views/activities/show.html.erb` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/views/activities/show.json.jbuilder` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/views/batches/_batch.json.jbuilder` | Active batch markers scoped to imported records. | Supersede | Atomic data snapshots and import transaction. |
| `app/views/batches/_form.html.erb` | Scaffold editing UI. Active batch markers scoped to imported records. | Retire | Catalog data comes from controlled imports. |
| `app/views/batches/edit.html.erb` | Scaffold editing UI. Active batch markers scoped to imported records. | Retire | Catalog data comes from controlled imports. |
| `app/views/batches/index.html.erb` | Active batch markers scoped to imported records. | Supersede | Atomic data snapshots and import transaction. |
| `app/views/batches/index.json.jbuilder` | Active batch markers scoped to imported records. | Supersede | Atomic data snapshots and import transaction. |
| `app/views/batches/new.html.erb` | Scaffold editing UI. Active batch markers scoped to imported records. | Retire | Catalog data comes from controlled imports. |
| `app/views/batches/show.html.erb` | Active batch markers scoped to imported records. | Supersede | Atomic data snapshots and import transaction. |
| `app/views/batches/show.json.jbuilder` | Active batch markers scoped to imported records. | Supersede | Atomic data snapshots and import transaction. |
| `app/views/blurbs/_blurb.json.jbuilder` | Global text content stored in cargo. | Retire | Site copy lives in maintained templates. |
| `app/views/blurbs/_form.html.erb` | Scaffold editing UI. Global text content stored in cargo. | Retire | Catalog data comes from controlled imports. |
| `app/views/blurbs/edit.html.erb` | Scaffold editing UI. Global text content stored in cargo. | Retire | Catalog data comes from controlled imports. |
| `app/views/blurbs/index.html.erb` | Global text content stored in cargo. | Retire | Site copy lives in maintained templates. |
| `app/views/blurbs/index.json.jbuilder` | Global text content stored in cargo. | Retire | Site copy lives in maintained templates. |
| `app/views/blurbs/new.html.erb` | Scaffold editing UI. Global text content stored in cargo. | Retire | Catalog data comes from controlled imports. |
| `app/views/blurbs/show.html.erb` | Global text content stored in cargo. | Retire | Site copy lives in maintained templates. |
| `app/views/blurbs/show.json.jbuilder` | Global text content stored in cargo. | Retire | Site copy lives in maintained templates. |
| `app/views/bots/_bot.json.jbuilder` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/views/bots/_form.html.erb` | Scaffold editing UI. Bot namespace and owned package browsing. | Retire | Catalog data comes from controlled imports. |
| `app/views/bots/edit.html.erb` | Scaffold editing UI. Bot namespace and owned package browsing. | Retire | Catalog data comes from controlled imports. |
| `app/views/bots/index.html.erb` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/views/bots/index.json.jbuilder` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/views/bots/new.html.erb` | Scaffold editing UI. Bot namespace and owned package browsing. | Retire | Catalog data comes from controlled imports. |
| `app/views/bots/show.html.erb` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/views/bots/show.js.erb` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/views/bots/show.json.jbuilder` | Bot namespace and owned package browsing. | Supersede | Forge namespace pages. |
| `app/views/categories/_category.json.jbuilder` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/views/categories/_form.html.erb` | Scaffold editing UI. Topic titles and package memberships. | Retire | Catalog data comes from controlled imports. |
| `app/views/categories/edit.html.erb` | Scaffold editing UI. Topic titles and package memberships. | Retire | Catalog data comes from controlled imports. |
| `app/views/categories/index.html.erb` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/views/categories/index.json.jbuilder` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/views/categories/new.html.erb` | Scaffold editing UI. Topic titles and package memberships. | Retire | Catalog data comes from controlled imports. |
| `app/views/categories/show.html.erb` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/views/categories/show.js.erb` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/views/categories/show.json.jbuilder` | Topic titles and package memberships. | Supersede | Subject and subcategory browse pages. |
| `app/views/contributions/_contribution.json.jbuilder` | User-to-package links and contribution scores. | Retire | Current contributor attribution stays with the source forge. |
| `app/views/contributions/_form.html.erb` | Scaffold editing UI. User-to-package links and contribution scores. | Retire | Catalog data comes from controlled imports. |
| `app/views/contributions/edit.html.erb` | Scaffold editing UI. User-to-package links and contribution scores. | Retire | Catalog data comes from controlled imports. |
| `app/views/contributions/index.html.erb` | User-to-package links and contribution scores. | Retire | Current contributor attribution stays with the source forge. |
| `app/views/contributions/index.json.jbuilder` | User-to-package links and contribution scores. | Retire | Current contributor attribution stays with the source forge. |
| `app/views/contributions/new.html.erb` | Scaffold editing UI. User-to-package links and contribution scores. | Retire | Catalog data comes from controlled imports. |
| `app/views/contributions/show.html.erb` | User-to-package links and contribution scores. | Retire | Current contributor attribution stays with the source forge. |
| `app/views/contributions/show.json.jbuilder` | User-to-package links and contribution scores. | Retire | Current contributor attribution stays with the source forge. |
| `app/views/counters/_counter.json.jbuilder` | Repository fork, star, issue and contributor counts. | Supersede | Forge observations and build-health fields. |
| `app/views/counters/_form.html.erb` | Scaffold editing UI. Repository fork, star, issue and contributor counts. | Retire | Catalog data comes from controlled imports. |
| `app/views/counters/edit.html.erb` | Scaffold editing UI. Repository fork, star, issue and contributor counts. | Retire | Catalog data comes from controlled imports. |
| `app/views/counters/index.html.erb` | Repository fork, star, issue and contributor counts. | Supersede | Forge observations and build-health fields. |
| `app/views/counters/index.json.jbuilder` | Repository fork, star, issue and contributor counts. | Supersede | Forge observations and build-health fields. |
| `app/views/counters/new.html.erb` | Scaffold editing UI. Repository fork, star, issue and contributor counts. | Retire | Catalog data comes from controlled imports. |
| `app/views/counters/show.html.erb` | Repository fork, star, issue and contributor counts. | Supersede | Forge observations and build-health fields. |
| `app/views/counters/show.json.jbuilder` | Repository fork, star, issue and contributor counts. | Supersede | Forge observations and build-health fields. |
| `app/views/cron_log_mailer/log_email.html.erb` | Sends or renders maintenance and error email. | Retire | Diagnostics stay in local logs. |
| `app/views/daters/_dater.json.jbuilder` | Created, pushed, updated and touched timestamps. | Supersede | Forge timestamps and dated catalog snapshots. |
| `app/views/daters/_form.html.erb` | Scaffold editing UI. Created, pushed, updated and touched timestamps. | Retire | Catalog data comes from controlled imports. |
| `app/views/daters/edit.html.erb` | Scaffold editing UI. Created, pushed, updated and touched timestamps. | Retire | Catalog data comes from controlled imports. |
| `app/views/daters/index.html.erb` | Created, pushed, updated and touched timestamps. | Supersede | Forge timestamps and dated catalog snapshots. |
| `app/views/daters/index.json.jbuilder` | Created, pushed, updated and touched timestamps. | Supersede | Forge timestamps and dated catalog snapshots. |
| `app/views/daters/new.html.erb` | Scaffold editing UI. Created, pushed, updated and touched timestamps. | Retire | Catalog data comes from controlled imports. |
| `app/views/daters/show.html.erb` | Created, pushed, updated and touched timestamps. | Supersede | Forge timestamps and dated catalog snapshots. |
| `app/views/daters/show.json.jbuilder` | Created, pushed, updated and touched timestamps. | Supersede | Forge timestamps and dated catalog snapshots. |
| `app/views/debug_log_mailer/log_email.html.erb` | Sends or renders maintenance and error email. | Retire | Diagnostics stay in local logs. |
| `app/views/debug_log_mailer/log_email.text.erb` | Sends or renders maintenance and error email. | Retire | Diagnostics stay in local logs. |
| `app/views/dependencies/_dependency.json.jbuilder` | Direct and transitive legacy REQUIRE edges. | Supersede | Current direct and reverse UUID dependency views. |
| `app/views/dependencies/_form.html.erb` | Scaffold editing UI. Direct and transitive legacy REQUIRE edges. | Retire | Catalog data comes from controlled imports. |
| `app/views/dependencies/edit.html.erb` | Scaffold editing UI. Direct and transitive legacy REQUIRE edges. | Retire | Catalog data comes from controlled imports. |
| `app/views/dependencies/index.html.erb` | Direct and transitive legacy REQUIRE edges. | Supersede | Current direct and reverse UUID dependency views. |
| `app/views/dependencies/index.json.jbuilder` | Direct and transitive legacy REQUIRE edges. | Supersede | Current direct and reverse UUID dependency views. |
| `app/views/dependencies/new.html.erb` | Scaffold editing UI. Direct and transitive legacy REQUIRE edges. | Retire | Catalog data comes from controlled imports. |
| `app/views/dependencies/show.html.erb` | Direct and transitive legacy REQUIRE edges. | Supersede | Current direct and reverse UUID dependency views. |
| `app/views/dependencies/show.json.jbuilder` | Direct and transitive legacy REQUIRE edges. | Supersede | Current direct and reverse UUID dependency views. |
| `app/views/discourse_news_items/_discourse_news_item.json.jbuilder` | Discourse links and news positions. | Retire | Community news stays on Discourse. |
| `app/views/discourse_news_items/_form.html.erb` | Scaffold editing UI. Discourse links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/discourse_news_items/edit.html.erb` | Scaffold editing UI. Discourse links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/discourse_news_items/index.html.erb` | Discourse links and news positions. | Retire | Community news stays on Discourse. |
| `app/views/discourse_news_items/index.json.jbuilder` | Discourse links and news positions. | Retire | Community news stays on Discourse. |
| `app/views/discourse_news_items/new.html.erb` | Scaffold editing UI. Discourse links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/discourse_news_items/show.html.erb` | Discourse links and news positions. | Retire | Community news stays on Discourse. |
| `app/views/discourse_news_items/show.json.jbuilder` | Discourse links and news positions. | Retire | Community news stays on Discourse. |
| `app/views/downloads/_download.json.jbuilder` | Downloadable spreadsheets and paths. | Supersede | Checksummed JSONL bulk export. |
| `app/views/downloads/_form.html.erb` | Scaffold editing UI. Downloadable spreadsheets and paths. | Retire | Catalog data comes from controlled imports. |
| `app/views/downloads/edit.html.erb` | Scaffold editing UI. Downloadable spreadsheets and paths. | Retire | Catalog data comes from controlled imports. |
| `app/views/downloads/index.html.erb` | Downloadable spreadsheets and paths. | Supersede | Checksummed JSONL bulk export. |
| `app/views/downloads/index.json.jbuilder` | Downloadable spreadsheets and paths. | Supersede | Checksummed JSONL bulk export. |
| `app/views/downloads/new.html.erb` | Scaffold editing UI. Downloadable spreadsheets and paths. | Retire | Catalog data comes from controlled imports. |
| `app/views/downloads/show.html.erb` | Downloadable spreadsheets and paths. | Supersede | Checksummed JSONL bulk export. |
| `app/views/downloads/show.json.jbuilder` | Downloadable spreadsheets and paths. | Supersede | Checksummed JSONL bulk export. |
| `app/views/dummies/_dummy.json.jbuilder` | Placeholder rows used by the scaffold. | Retire | No catalog data or user behavior. |
| `app/views/dummies/_form.html.erb` | Scaffold editing UI. Placeholder rows used by the scaffold. | Retire | Catalog data comes from controlled imports. |
| `app/views/dummies/edit.html.erb` | Scaffold editing UI. Placeholder rows used by the scaffold. | Retire | Catalog data comes from controlled imports. |
| `app/views/dummies/index.html.erb` | Placeholder rows used by the scaffold. | Retire | No catalog data or user behavior. |
| `app/views/dummies/index.json.jbuilder` | Placeholder rows used by the scaffold. | Retire | No catalog data or user behavior. |
| `app/views/dummies/new.html.erb` | Scaffold editing UI. Placeholder rows used by the scaffold. | Retire | Catalog data comes from controlled imports. |
| `app/views/dummies/show.html.erb` | Placeholder rows used by the scaffold. | Retire | No catalog data or user behavior. |
| `app/views/dummies/show.json.jbuilder` | Placeholder rows used by the scaffold. | Retire | No catalog data or user behavior. |
| `app/views/error_log_mailer/log_email.html.erb` | Sends or renders maintenance and error email. | Retire | Diagnostics stay in local logs. |
| `app/views/errors/index.html.erb` | Error pages and a catch-all route. | Supersede | Rails status responses. |
| `app/views/errors/pardon.html.erb` | Error pages and a catch-all route. | Supersede | Rails status responses. |
| `app/views/feeds/_feed.json.jbuilder` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/views/feeds/_form.html.erb` | Scaffold editing UI. Named groupings of news items. | Retire | Catalog data comes from controlled imports. |
| `app/views/feeds/edit.html.erb` | Scaffold editing UI. Named groupings of news items. | Retire | Catalog data comes from controlled imports. |
| `app/views/feeds/index.html.erb` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/views/feeds/index.json.jbuilder` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/views/feeds/new.html.erb` | Scaffold editing UI. Named groupings of news items. | Retire | Catalog data comes from controlled imports. |
| `app/views/feeds/show.html.erb` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/views/feeds/show.json.jbuilder` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/views/feeds/show.rss.builder` | Named groupings of news items. | Retire | Generic news feeds are outside the package index. |
| `app/views/github_news_items/_form.html.erb` | Scaffold editing UI. GitHub news links and positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/github_news_items/_github_news_item.json.jbuilder` | GitHub news links and positions. | Retire | Package source activity supplies relevant repository context. |
| `app/views/github_news_items/edit.html.erb` | Scaffold editing UI. GitHub news links and positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/github_news_items/index.html.erb` | GitHub news links and positions. | Retire | Package source activity supplies relevant repository context. |
| `app/views/github_news_items/index.json.jbuilder` | GitHub news links and positions. | Retire | Package source activity supplies relevant repository context. |
| `app/views/github_news_items/new.html.erb` | Scaffold editing UI. GitHub news links and positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/github_news_items/show.html.erb` | GitHub news links and positions. | Retire | Package source activity supplies relevant repository context. |
| `app/views/github_news_items/show.json.jbuilder` | GitHub news links and positions. | Retire | Package source activity supplies relevant repository context. |
| `app/views/global/autocomplete.html.erb` | Observer presentation helper or scaffold for autocomplete. | Supersede | Current shared layout and Rails HTML/API views. |
| `app/views/infos/_form.html.erb` | Scaffold editing UI. Cached user and organization public account metrics. | Retire | Catalog data comes from controlled imports. |
| `app/views/infos/_info.json.jbuilder` | Cached user and organization public account metrics. | Retire | Source forge owns social metrics. |
| `app/views/infos/edit.html.erb` | Scaffold editing UI. Cached user and organization public account metrics. | Retire | Catalog data comes from controlled imports. |
| `app/views/infos/index.html.erb` | Cached user and organization public account metrics. | Retire | Source forge owns social metrics. |
| `app/views/infos/index.json.jbuilder` | Cached user and organization public account metrics. | Retire | Source forge owns social metrics. |
| `app/views/infos/new.html.erb` | Scaffold editing UI. Cached user and organization public account metrics. | Retire | Catalog data comes from controlled imports. |
| `app/views/infos/show.html.erb` | Cached user and organization public account metrics. | Retire | Source forge owns social metrics. |
| `app/views/infos/show.json.jbuilder` | Cached user and organization public account metrics. | Retire | Source forge owns social metrics. |
| `app/views/labels/_form.html.erb` | Scaffold editing UI. Package-category join rows. | Retire | Catalog data comes from controlled imports. |
| `app/views/labels/_label.json.jbuilder` | Package-category join rows. | Supersede | Multilabel catalog evidence. |
| `app/views/labels/edit.html.erb` | Scaffold editing UI. Package-category join rows. | Retire | Catalog data comes from controlled imports. |
| `app/views/labels/index.html.erb` | Package-category join rows. | Supersede | Multilabel catalog evidence. |
| `app/views/labels/index.json.jbuilder` | Package-category join rows. | Supersede | Multilabel catalog evidence. |
| `app/views/labels/new.html.erb` | Scaffold editing UI. Package-category join rows. | Retire | Catalog data comes from controlled imports. |
| `app/views/labels/show.html.erb` | Package-category join rows. | Supersede | Multilabel catalog evidence. |
| `app/views/labels/show.json.jbuilder` | Package-category join rows. | Supersede | Multilabel catalog evidence. |
| `app/views/layouts/_categories_side_bar.html.erb` | Shared UI for categories side bar. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_default_side_bar.html.erb` | Shared UI for default side bar. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_fork_footer.html.erb` | Shared panel for fork footer. | Retire | Obsolete Observer-specific navigation and controls. |
| `app/views/layouts/_info.html.erb` | Shared UI for info. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_log_side_bar.html.erb` | Shared panel for log side bar. | Retire | Obsolete Observer-specific navigation and controls. |
| `app/views/layouts/_made_with_love_panel.html.erb` | Shared UI for made with love panel. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_mobile_toggle_panel.html.erb` | Shared UI for mobile toggle panel. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_modal.html.erb` | Shared panel for modal. | Retire | Obsolete Observer-specific navigation and controls. |
| `app/views/layouts/_navbar.html.erb` | Shared UI for navbar. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_news_side_bar.html.erb` | Shared panel for news side bar. | Retire | Obsolete Observer-specific navigation and controls. |
| `app/views/layouts/_package_error_area.html.erb` | Shared UI for package error area. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_package_list.html.erb` | Shared UI for package list. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_package_main_area.html.erb` | Shared UI for package main area. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_package_pagination.html.erb` | Shared UI for package pagination. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_pagination_js.html.erb` | Shared UI for pagination js. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_profile.html.erb` | Shared UI for profile. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_readme.html.erb` | Shared UI for readme. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/_trending_main_area.html.erb` | Shared UI for trending main area. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/application.html.erb` | Shared UI for application. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/error_page.html.erb` | Shared UI for error page. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/mailer.html.erb` | Shared UI for mailer. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/layouts/mailer.text.erb` | Shared UI for mailer. | Supersede | Current responsive layout, search navigation or package page. |
| `app/views/logs/_form.html.erb` | Scaffold editing UI. Stored operations output and log viewing. | Retire | Catalog data comes from controlled imports. |
| `app/views/logs/_log.json.jbuilder` | Stored operations output and log viewing. | Retire | Sandia worker logs stay local. |
| `app/views/logs/_log_file.html.erb` | Stored operations output and log viewing. | Retire | Sandia worker logs stay local. |
| `app/views/logs/edit.html.erb` | Scaffold editing UI. Stored operations output and log viewing. | Retire | Catalog data comes from controlled imports. |
| `app/views/logs/index.html.erb` | Stored operations output and log viewing. | Retire | Sandia worker logs stay local. |
| `app/views/logs/index.json.jbuilder` | Stored operations output and log viewing. | Retire | Sandia worker logs stay local. |
| `app/views/logs/new.html.erb` | Scaffold editing UI. Stored operations output and log viewing. | Retire | Catalog data comes from controlled imports. |
| `app/views/logs/show.html.erb` | Stored operations output and log viewing. | Retire | Sandia worker logs stay local. |
| `app/views/logs/show.json.jbuilder` | Stored operations output and log viewing. | Retire | Sandia worker logs stay local. |
| `app/views/models/_form.html.erb` | Scaffold editing UI. Scaffolded model inventory. | Retire | Catalog data comes from controlled imports. |
| `app/views/models/_model.json.jbuilder` | Scaffolded model inventory. | Retire | No visitor workflow. |
| `app/views/models/edit.html.erb` | Scaffold editing UI. Scaffolded model inventory. | Retire | Catalog data comes from controlled imports. |
| `app/views/models/index.html.erb` | Scaffolded model inventory. | Retire | No visitor workflow. |
| `app/views/models/index.json.jbuilder` | Scaffolded model inventory. | Retire | No visitor workflow. |
| `app/views/models/new.html.erb` | Scaffold editing UI. Scaffolded model inventory. | Retire | Catalog data comes from controlled imports. |
| `app/views/models/show.html.erb` | Scaffolded model inventory. | Retire | No visitor workflow. |
| `app/views/models/show.json.jbuilder` | Scaffolded model inventory. | Retire | No visitor workflow. |
| `app/views/news_items/_form.html.erb` | Scaffold editing UI. Typed links, order and target records for news. | Retire | Catalog data comes from controlled imports. |
| `app/views/news_items/_news_item.json.jbuilder` | Typed links, order and target records for news. | Retire | Generic news aggregation falls outside package discovery. |
| `app/views/news_items/edit.html.erb` | Scaffold editing UI. Typed links, order and target records for news. | Retire | Catalog data comes from controlled imports. |
| `app/views/news_items/index.html.erb` | Typed links, order and target records for news. | Retire | Generic news aggregation falls outside package discovery. |
| `app/views/news_items/index.json.jbuilder` | Typed links, order and target records for news. | Retire | Generic news aggregation falls outside package discovery. |
| `app/views/news_items/new.html.erb` | Scaffold editing UI. Typed links, order and target records for news. | Retire | Catalog data comes from controlled imports. |
| `app/views/news_items/show.html.erb` | Typed links, order and target records for news. | Retire | Generic news aggregation falls outside package discovery. |
| `app/views/news_items/show.json.jbuilder` | Typed links, order and target records for news. | Retire | Generic news aggregation falls outside package discovery. |
| `app/views/organizations/_form.html.erb` | Scaffold editing UI. Organization identity and owned packages. | Retire | Catalog data comes from controlled imports. |
| `app/views/organizations/_organization.json.jbuilder` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/views/organizations/edit.html.erb` | Scaffold editing UI. Organization identity and owned packages. | Retire | Catalog data comes from controlled imports. |
| `app/views/organizations/index.html.erb` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/views/organizations/index.json.jbuilder` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/views/organizations/new.html.erb` | Scaffold editing UI. Organization identity and owned packages. | Retire | Catalog data comes from controlled imports. |
| `app/views/organizations/show.html.erb` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/views/organizations/show.js.erb` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/views/organizations/show.json.jbuilder` | Organization identity and owned packages. | Supersede | Forge namespace attribution and package listings. |
| `app/views/packages/_activity.html.erb` | Weekly commits and recent commit count. | Port | Repository activity from bare Git mirrors. |
| `app/views/packages/_counter.html.erb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/_dater.html.erb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/_form.html.erb` | Scaffold editing UI. Searchable package name, description, owner, README, homepage and status. | Retire | Catalog data comes from controlled imports. |
| `app/views/packages/_package.json.jbuilder` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/_require.html.erb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/_versions.html.erb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/edit.html.erb` | Scaffold editing UI. Searchable package name, description, owner, README, homepage and status. | Retire | Catalog data comes from controlled imports. |
| `app/views/packages/index.html.erb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/index.js.erb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/index.json.jbuilder` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/new.html.erb` | Scaffold editing UI. Searchable package name, description, owner, README, homepage and status. | Retire | Catalog data comes from controlled imports. |
| `app/views/packages/show.html.erb` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/packages/show.json.jbuilder` | Searchable package name, description, owner, README, homepage and status. | Supersede | UUID-based package index and detail pages. |
| `app/views/profiles/_form.html.erb` | Scaffold editing UI. Public GitHub nickname, company, location, bio and website. | Retire | Catalog data comes from controlled imports. |
| `app/views/profiles/_profile.json.jbuilder` | Public GitHub nickname, company, location, bio and website. | Retire | Source forge owns personal profiles. |
| `app/views/profiles/edit.html.erb` | Scaffold editing UI. Public GitHub nickname, company, location, bio and website. | Retire | Catalog data comes from controlled imports. |
| `app/views/profiles/index.html.erb` | Public GitHub nickname, company, location, bio and website. | Retire | Source forge owns personal profiles. |
| `app/views/profiles/index.json.jbuilder` | Public GitHub nickname, company, location, bio and website. | Retire | Source forge owns personal profiles. |
| `app/views/profiles/new.html.erb` | Scaffold editing UI. Public GitHub nickname, company, location, bio and website. | Retire | Catalog data comes from controlled imports. |
| `app/views/profiles/show.html.erb` | Public GitHub nickname, company, location, bio and website. | Retire | Source forge owns personal profiles. |
| `app/views/profiles/show.json.jbuilder` | Public GitHub nickname, company, location, bio and website. | Retire | Source forge owns personal profiles. |
| `app/views/reddit_news_items/_form.html.erb` | Scaffold editing UI. Reddit links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/reddit_news_items/_reddit_news_item.json.jbuilder` | Reddit links and news positions. | Retire | Community news stays on Reddit. |
| `app/views/reddit_news_items/edit.html.erb` | Scaffold editing UI. Reddit links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/reddit_news_items/index.html.erb` | Reddit links and news positions. | Retire | Community news stays on Reddit. |
| `app/views/reddit_news_items/index.json.jbuilder` | Reddit links and news positions. | Retire | Community news stays on Reddit. |
| `app/views/reddit_news_items/new.html.erb` | Scaffold editing UI. Reddit links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/reddit_news_items/show.html.erb` | Reddit links and news positions. | Retire | Community news stays on Reddit. |
| `app/views/reddit_news_items/show.json.jbuilder` | Reddit links and news positions. | Retire | Community news stays on Reddit. |
| `app/views/references/_form.html.erb` | Scaffold editing UI. External reference links for feeds. | Retire | Catalog data comes from controlled imports. |
| `app/views/references/_reference.json.jbuilder` | External reference links for feeds. | Retire | Retained links are attached to current catalog evidence. |
| `app/views/references/edit.html.erb` | Scaffold editing UI. External reference links for feeds. | Retire | Catalog data comes from controlled imports. |
| `app/views/references/index.html.erb` | External reference links for feeds. | Retire | Retained links are attached to current catalog evidence. |
| `app/views/references/index.json.jbuilder` | External reference links for feeds. | Retire | Retained links are attached to current catalog evidence. |
| `app/views/references/new.html.erb` | Scaffold editing UI. External reference links for feeds. | Retire | Catalog data comes from controlled imports. |
| `app/views/references/show.html.erb` | External reference links for feeds. | Retire | Retained links are attached to current catalog evidence. |
| `app/views/references/show.json.jbuilder` | External reference links for feeds. | Retire | Retained links are attached to current catalog evidence. |
| `app/views/releases/_form.html.erb` | Scaffold editing UI. Julia runtime tags and publication dates. | Retire | Catalog data comes from controlled imports. |
| `app/views/releases/_release.json.jbuilder` | Julia runtime tags and publication dates. | Retire | Runtime release history lives on the Julia release site. |
| `app/views/releases/edit.html.erb` | Scaffold editing UI. Julia runtime tags and publication dates. | Retire | Catalog data comes from controlled imports. |
| `app/views/releases/index.html.erb` | Julia runtime tags and publication dates. | Retire | Runtime release history lives on the Julia release site. |
| `app/views/releases/index.json.jbuilder` | Julia runtime tags and publication dates. | Retire | Runtime release history lives on the Julia release site. |
| `app/views/releases/new.html.erb` | Scaffold editing UI. Julia runtime tags and publication dates. | Retire | Catalog data comes from controlled imports. |
| `app/views/releases/show.html.erb` | Julia runtime tags and publication dates. | Retire | Runtime release history lives on the Julia release site. |
| `app/views/releases/show.json.jbuilder` | Julia runtime tags and publication dates. | Retire | Runtime release history lives on the Julia release site. |
| `app/views/repositories/_form.html.erb` | Scaffold editing UI. Package-to-source URL records. | Retire | Catalog data comes from controlled imports. |
| `app/views/repositories/_repository.json.jbuilder` | Package-to-source URL records. | Supersede | Verified source URL, forge and subdirectory. |
| `app/views/repositories/edit.html.erb` | Scaffold editing UI. Package-to-source URL records. | Retire | Catalog data comes from controlled imports. |
| `app/views/repositories/index.html.erb` | Package-to-source URL records. | Supersede | Verified source URL, forge and subdirectory. |
| `app/views/repositories/index.json.jbuilder` | Package-to-source URL records. | Supersede | Verified source URL, forge and subdirectory. |
| `app/views/repositories/new.html.erb` | Scaffold editing UI. Package-to-source URL records. | Retire | Catalog data comes from controlled imports. |
| `app/views/repositories/show.html.erb` | Package-to-source URL records. | Supersede | Verified source URL, forge and subdirectory. |
| `app/views/repositories/show.json.jbuilder` | Package-to-source URL records. | Supersede | Verified source URL, forge and subdirectory. |
| `app/views/searches/_form.html.erb` | Scaffold editing UI. Autocomplete and package searches scoped by topic, owner or dependency. | Retire | Catalog data comes from controlled imports. |
| `app/views/searches/_search.json.jbuilder` | Autocomplete and package searches scoped by topic, owner or dependency. | Supersede | Server-rendered filtered search. |
| `app/views/searches/edit.html.erb` | Scaffold editing UI. Autocomplete and package searches scoped by topic, owner or dependency. | Retire | Catalog data comes from controlled imports. |
| `app/views/searches/index.html.erb` | Autocomplete and package searches scoped by topic, owner or dependency. | Supersede | Server-rendered filtered search. |
| `app/views/searches/index.js.erb` | Autocomplete and package searches scoped by topic, owner or dependency. | Supersede | Server-rendered filtered search. |
| `app/views/searches/index.json.jbuilder` | Autocomplete and package searches scoped by topic, owner or dependency. | Supersede | Server-rendered filtered search. |
| `app/views/searches/new.html.erb` | Scaffold editing UI. Autocomplete and package searches scoped by topic, owner or dependency. | Retire | Catalog data comes from controlled imports. |
| `app/views/searches/show.html.erb` | Autocomplete and package searches scoped by topic, owner or dependency. | Supersede | Server-rendered filtered search. |
| `app/views/searches/show.json.jbuilder` | Autocomplete and package searches scoped by topic, owner or dependency. | Supersede | Server-rendered filtered search. |
| `app/views/settings/_form.html.erb` | Scaffold editing UI. Settings and filter controls. | Retire | Catalog data comes from controlled imports. |
| `app/views/settings/_setting.json.jbuilder` | Settings and filter controls. | Supersede | Query parameters for shareable catalog views. |
| `app/views/settings/edit.html.erb` | Scaffold editing UI. Settings and filter controls. | Retire | Catalog data comes from controlled imports. |
| `app/views/settings/index.html.erb` | Settings and filter controls. | Supersede | Query parameters for shareable catalog views. |
| `app/views/settings/index.json.jbuilder` | Settings and filter controls. | Supersede | Query parameters for shareable catalog views. |
| `app/views/settings/new.html.erb` | Scaffold editing UI. Settings and filter controls. | Retire | Catalog data comes from controlled imports. |
| `app/views/settings/show.html.erb` | Settings and filter controls. | Supersede | Query parameters for shareable catalog views. |
| `app/views/settings/show.json.jbuilder` | Settings and filter controls. | Supersede | Query parameters for shareable catalog views. |
| `app/views/stack_overflow_news_items/_form.html.erb` | Scaffold editing UI. Stack Overflow links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/stack_overflow_news_items/_stack_overflow_news_item.json.jbuilder` | Stack Overflow links and news positions. | Retire | Discussion and support stay on the linked sites. |
| `app/views/stack_overflow_news_items/edit.html.erb` | Scaffold editing UI. Stack Overflow links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/stack_overflow_news_items/index.html.erb` | Stack Overflow links and news positions. | Retire | Discussion and support stay on the linked sites. |
| `app/views/stack_overflow_news_items/index.json.jbuilder` | Stack Overflow links and news positions. | Retire | Discussion and support stay on the linked sites. |
| `app/views/stack_overflow_news_items/new.html.erb` | Scaffold editing UI. Stack Overflow links and news positions. | Retire | Catalog data comes from controlled imports. |
| `app/views/stack_overflow_news_items/show.html.erb` | Stack Overflow links and news positions. | Retire | Discussion and support stay on the linked sites. |
| `app/views/stack_overflow_news_items/show.json.jbuilder` | Stack Overflow links and news positions. | Retire | Discussion and support stay on the linked sites. |
| `app/views/statics/about.html.erb` | About and static product information. | Supersede | Current catalog introduction. |
| `app/views/subscriptions/_form.html.erb` | Scaffold editing UI. Feed and news item membership. | Retire | Catalog data comes from controlled imports. |
| `app/views/subscriptions/_subscription.json.jbuilder` | Feed and news item membership. | Retire | Generic feeds and automatic mail are retired. |
| `app/views/subscriptions/edit.html.erb` | Scaffold editing UI. Feed and news item membership. | Retire | Catalog data comes from controlled imports. |
| `app/views/subscriptions/index.html.erb` | Feed and news item membership. | Retire | Generic feeds and automatic mail are retired. |
| `app/views/subscriptions/index.json.jbuilder` | Feed and news item membership. | Retire | Generic feeds and automatic mail are retired. |
| `app/views/subscriptions/new.html.erb` | Scaffold editing UI. Feed and news item membership. | Retire | Catalog data comes from controlled imports. |
| `app/views/subscriptions/show.html.erb` | Feed and news item membership. | Retire | Generic feeds and automatic mail are retired. |
| `app/views/subscriptions/show.json.jbuilder` | Feed and news item membership. | Retire | Generic feeds and automatic mail are retired. |
| `app/views/trending_daily_news_items/_form.html.erb` | Scaffold editing UI. Ordered daily feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_daily_news_items/_trending_daily_news_item.json.jbuilder` | Ordered daily feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_daily_news_items/edit.html.erb` | Scaffold editing UI. Ordered daily feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_daily_news_items/index.html.erb` | Ordered daily feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_daily_news_items/index.json.jbuilder` | Ordered daily feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_daily_news_items/new.html.erb` | Scaffold editing UI. Ordered daily feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_daily_news_items/show.html.erb` | Ordered daily feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_daily_news_items/show.json.jbuilder` | Ordered daily feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_monthly_news_items/_form.html.erb` | Scaffold editing UI. Ordered monthly feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_monthly_news_items/_trending_monthly_news_item.json.jbuilder` | Ordered monthly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_monthly_news_items/edit.html.erb` | Scaffold editing UI. Ordered monthly feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_monthly_news_items/index.html.erb` | Ordered monthly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_monthly_news_items/index.json.jbuilder` | Ordered monthly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_monthly_news_items/new.html.erb` | Scaffold editing UI. Ordered monthly feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_monthly_news_items/show.html.erb` | Ordered monthly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_monthly_news_items/show.json.jbuilder` | Ordered monthly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_weekly_news_items/_form.html.erb` | Scaffold editing UI. Ordered weekly feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_weekly_news_items/_trending_weekly_news_item.json.jbuilder` | Ordered weekly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_weekly_news_items/edit.html.erb` | Scaffold editing UI. Ordered weekly feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_weekly_news_items/index.html.erb` | Ordered weekly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_weekly_news_items/index.json.jbuilder` | Ordered weekly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_weekly_news_items/new.html.erb` | Scaffold editing UI. Ordered weekly feeds backed by stored package names. | Retire | Catalog data comes from controlled imports. |
| `app/views/trending_weekly_news_items/show.html.erb` | Ordered weekly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trending_weekly_news_items/show.json.jbuilder` | Ordered weekly feeds backed by stored package names. | Supersede | Package-server request ranking. |
| `app/views/trendings/_form.html.erb` | Scaffold editing UI. Visitor ranking and period selection. | Retire | Catalog data comes from controlled imports. |
| `app/views/trendings/_trending.json.jbuilder` | Visitor ranking and period selection. | Supersede | Dated package-server request rankings. |
| `app/views/trendings/edit.html.erb` | Scaffold editing UI. Visitor ranking and period selection. | Retire | Catalog data comes from controlled imports. |
| `app/views/trendings/index.html.erb` | Visitor ranking and period selection. | Supersede | Dated package-server request rankings. |
| `app/views/trendings/index.json.jbuilder` | Visitor ranking and period selection. | Supersede | Dated package-server request rankings. |
| `app/views/trendings/new.html.erb` | Scaffold editing UI. Visitor ranking and period selection. | Retire | Catalog data comes from controlled imports. |
| `app/views/trendings/show.html.erb` | Visitor ranking and period selection. | Supersede | Dated package-server request rankings. |
| `app/views/trendings/show.json.jbuilder` | Visitor ranking and period selection. | Supersede | Dated package-server request rankings. |
| `app/views/users/_form.html.erb` | Scaffold editing UI. Public GitHub user identity and package associations. | Retire | Catalog data comes from controlled imports. |
| `app/views/users/_supported_packages.html.erb` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/views/users/_user.json.jbuilder` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/views/users/edit.html.erb` | Scaffold editing UI. Public GitHub user identity and package associations. | Retire | Catalog data comes from controlled imports. |
| `app/views/users/index.html.erb` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/views/users/index.json.jbuilder` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/views/users/new.html.erb` | Scaffold editing UI. Public GitHub user identity and package associations. | Retire | Catalog data comes from controlled imports. |
| `app/views/users/show.html.erb` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/views/users/show.json.jbuilder` | Public GitHub user identity and package associations. | Supersede | Forge namespace pages and source attribution. |
| `app/views/versions/_form.html.erb` | Scaffold editing UI. METADATA release numbers and Git SHA-1. | Retire | Catalog data comes from controlled imports. |
| `app/views/versions/_version.json.jbuilder` | METADATA release numbers and Git SHA-1. | Supersede | Registry releases, yanks, compatibility and source tree hashes. |
| `app/views/versions/edit.html.erb` | Scaffold editing UI. METADATA release numbers and Git SHA-1. | Retire | Catalog data comes from controlled imports. |
| `app/views/versions/index.html.erb` | METADATA release numbers and Git SHA-1. | Supersede | Registry releases, yanks, compatibility and source tree hashes. |
| `app/views/versions/index.json.jbuilder` | METADATA release numbers and Git SHA-1. | Supersede | Registry releases, yanks, compatibility and source tree hashes. |
| `app/views/versions/new.html.erb` | Scaffold editing UI. METADATA release numbers and Git SHA-1. | Retire | Catalog data comes from controlled imports. |
| `app/views/versions/show.html.erb` | METADATA release numbers and Git SHA-1. | Supersede | Registry releases, yanks, compatibility and source tree hashes. |
| `app/views/versions/show.json.jbuilder` | METADATA release numbers and Git SHA-1. | Supersede | Registry releases, yanks, compatibility and source tree hashes. |
| `app/views/visits/_form.html.erb` | Scaffold editing UI. Ahoy visitor and session tracking. | Retire | Catalog data comes from controlled imports. |
| `app/views/visits/_visit.json.jbuilder` | Ahoy visitor and session tracking. | Retire | Old tracking data is excluded from the catalog. |
| `app/views/visits/edit.html.erb` | Scaffold editing UI. Ahoy visitor and session tracking. | Retire | Catalog data comes from controlled imports. |
| `app/views/visits/index.html.erb` | Ahoy visitor and session tracking. | Retire | Old tracking data is excluded from the catalog. |
| `app/views/visits/index.json.jbuilder` | Ahoy visitor and session tracking. | Retire | Old tracking data is excluded from the catalog. |
| `app/views/visits/new.html.erb` | Scaffold editing UI. Ahoy visitor and session tracking. | Retire | Catalog data comes from controlled imports. |
| `app/views/visits/show.html.erb` | Ahoy visitor and session tracking. | Retire | Old tracking data is excluded from the catalog. |
| `app/views/visits/show.json.jbuilder` | Ahoy visitor and session tracking. | Retire | Old tracking data is excluded from the catalog. |
| `bin/bundle` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `bin/delayed_job` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `bin/rails` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `bin/rake` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `bin/setup` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `bin/update` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `config.ru` | Observer command-line, boot or dependency tooling. | Supersede | Current Rails and standalone pipeline entry points. |
| `config/LICENSE` | Observer configuration for LICENSE. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/application.rb` | Observer configuration for application. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/boot.rb` | Observer configuration for boot. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/cable.yml` | Observer configuration for cable. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/database.yml` | Observer configuration for database. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/environment.rb` | Observer configuration for environment. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/environments/development.rb` | Observer configuration for development. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/environments/production.rb` | Observer configuration for production. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/environments/test.rb` | Observer configuration for test. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/ahoy.rb` | Configuration for visitor tracking. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/application_controller_renderer.rb` | Observer configuration for application controller renderer. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/assets.rb` | Observer configuration for assets. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/backtrace_silencers.rb` | Observer configuration for backtrace silencers. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/cookies_serializer.rb` | Observer configuration for cookies serializer. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/delayed_job.rb` | Observer configuration for delayed job. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/filter_parameter_logging.rb` | Observer configuration for filter parameter logging. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/inflections.rb` | Observer configuration for inflections. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/julia_observer_globals.rb` | File and runtime constants shared by the old workers. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/julia_observer_methods.rb` | Shared application and package helpers. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/julia_observer_requests.rb` | HTTP acquisition and throttling helpers. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/lograge.rb` | Observer configuration for lograge. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/mime_types.rb` | Observer configuration for mime types. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/new_framework_defaults.rb` | Observer configuration for new framework defaults. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/rack_attack.rb` | Observer configuration for rack attack. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/rack_cors.rb` | Observer configuration for rack cors. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/redcarpet.rb` | Observer configuration for redcarpet. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/rubyzip.rb` | Observer configuration for rubyzip. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/session_store.rb` | Observer configuration for session store. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/initializers/wrap_parameters.rb` | Observer configuration for wrap parameters. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/locales/en.yml` | Observer configuration for en. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/puma.rb` | Observer configuration for puma. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/routes.rb` | Routes over package browsing, news and scaffolds. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/schedule.rb` | Recurring Rails worker schedule. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/secrets.yml` | Observer configuration for secrets. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/sitemap.rb` | Package sitemap configuration. | Supersede | Current Rails settings and Sandia worker configuration. |
| `config/spring.rb` | Observer configuration for spring. | Supersede | Current Rails settings and Sandia worker configuration. |
| `db/migrate/20161216061314_create_packages.rb` | Applies the Observer schema change to create packages. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161216064946_create_repositories.rb` | Applies the Observer schema change to create repositories. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161216192028_create_versions.rb` | Applies the Observer schema change to create versions. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161216204759_create_counters.rb` | Applies the Observer schema change to create counters. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161216230023_add_description_to_packages.rb` | Applies the Observer schema change to add description to packages. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161217013003_create_daters.rb` | Applies the Observer schema change to create daters. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161217022927_create_categories.rb` | Applies the Observer schema change to create categories. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161217074313_add_name_index_to_packages.rb` | Applies the Observer schema change to add name index to packages. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161217200449_create_dummies.rb` | Applies the Observer schema change to create dummies. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218012141_add_homepage_to_packages.rb` | Applies the Observer schema change to add homepage to packages. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218025016_add_touched_to_dater.rb` | Applies the Observer schema change to add touched to dater. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218031255_create_users.rb` | Applies the Observer schema change to create users. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218031956_create_contributions.rb` | Applies the Observer schema change to create contributions. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218032007_create_ownerships.rb` | Applies the Observer schema change to create ownerships. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218040717_add_score_to_contributions.rb` | Applies the Observer schema change to add score to contributions. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218040901_add_avatar_to_users.rb` | Applies the Observer schema change to add avatar to users. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218045011_add_contributor_to_counters.rb` | Applies the Observer schema change to add contributor to counters. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218062422_drop_ownerships.rb` | Applies the Observer schema change to drop ownerships. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218063445_add_owner_to_packages.rb` | Applies the Observer schema change to add owner to packages. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161218070009_create_organizations.rb` | Applies the Observer schema change to create organizations. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161219001906_create_readmes.rb` | Applies the Observer schema change to create readmes. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161221053013_create_labels.rb` | Applies the Observer schema change to create labels. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161222054629_create_crono_jobs.rb` | Applies the Observer schema change to create crono jobs. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161223042935_create_profiles.rb` | Applies the Observer schema change to create profiles. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161223044158_create_infos.rb` | Applies the Observer schema change to create infos. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161223050553_add_created_to_profile.rb` | Applies the Observer schema change to add created to profile. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161223050636_remove_created_from_info.rb` | Applies the Observer schema change to remove created from info. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161223050757_add_gists_to_info.rb` | Applies the Observer schema change to add gists to info. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20161224040936_drop_table_crono_jobs.rb` | Applies the Observer schema change to drop table crono jobs. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170103061648_create_batches.rb` | Applies the Observer schema change to create batches. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170107033607_create_activities.rb` | Applies the Observer schema change to create activities. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170108022708_add_recent_commit_count_to_activities.rb` | Applies the Observer schema change to add recent commit count to activities. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170126064242_create_delayed_jobs.rb` | Applies the Observer schema change to create delayed jobs. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170130063951_create_news_items.rb` | Applies the Observer schema change to create news items. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170130065958_add_type_to_news_items.rb` | Applies the Observer schema change to add type to news items. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170130070056_add_position_to_news_items.rb` | Applies the Observer schema change to add position to news items. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170130074038_create_references.rb` | Applies the Observer schema change to create references. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170130164317_create_blurbs.rb` | Applies the Observer schema change to create blurbs. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170205193744_create_feeds.rb` | Applies the Observer schema change to create feeds. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170205194030_create_subscriptions.rb` | Applies the Observer schema change to create subscriptions. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170211230527_add_is_registered_to_packages.rb` | Applies the Observer schema change to add is registered to packages. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170220050557_create_downloads.rb` | Applies the Observer schema change to create downloads. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170223051655_create_releases.rb` | Applies the Observer schema change to create releases. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170405232451_add_pg_trgm_extension_to_db.rb` | Applies the Observer schema change to add pg trgm extension to db. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170405234312_add_pg_search_dmetaphone_support_functions.rb` | Applies the Observer schema change to add pg search dmetaphone support functions. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170409023113_drop_readmes.rb` | Applies the Observer schema change to drop readmes. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170409023141_add_readme_to_packages.rb` | Applies the Observer schema change to add readme to packages. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170409023732_add_readme_type_to_packages.rb` | Applies the Observer schema change to add readme type to packages. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170409030709_remove_pg_search_dmetaphone_support.rb` | Applies the Observer schema change to remove pg search dmetaphone support. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170409061034_create_dependencies.rb` | Applies the Observer schema change to create dependencies. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170409061622_add_is_shallow_to_dependencies.rb` | Applies the Observer schema change to add is shallow to dependencies. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170624212900_create_visits.rb` | Applies the Observer schema change to create visits. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20170624212901_create_ahoy_events.rb` | Applies the Observer schema change to create ahoy events. | Supersede | The current Rails schema owns catalog persistence. |
| `db/migrate/20180420003143_create_bots.rb` | Applies the Observer schema change to create bots. | Supersede | The current Rails schema owns catalog persistence. |
| `db/schema.rb` | Observer database tables, columns and indexes. | Supersede | UUID catalog schema and raw source snapshots. |
| `db/seeds.rb` | Bootstraps the Observer database. | Supersede | Seed the v3 catalog from Sandia snapshots. |
| `lib/assets/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `lib/tasks/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `lib/tasks/auto_annotate_models.rake` | Annotates Rails model schema in source comments. | Retire | Generated comments are unnecessary for catalog portability. |
| `lib/tasks/cache.rake` | Provides shared Observer file and cache helpers. | Supersede | Standalone raw response caches. |
| `lib/tasks/crawl.rake` | Runs crawlers over catalog seeds. | Supersede | Source-specific discovery commands. |
| `lib/tasks/db.rake` | Promotes and manages Observer database batches. | Supersede | UUID upserts and dependency import transaction. |
| `lib/tasks/decibans.rake` | Imports curated category assignments. | Supersede | Historical holdout and package evidence taxonomy. |
| `lib/tasks/downloads.rake` | Writes registered package list to zipped spreadsheet. | Supersede | Checksummed catalog snapshot. |
| `lib/tasks/github.rake` | Collects repository, README, contributor, owner and activity observations. | Supersede | Forge snapshots and verified Git activity summaries. |
| `lib/tasks/job.rake` | Enqueues Observer refresh jobs. | Supersede | Sandia launchd jobs. |
| `lib/tasks/metadata.rake` | Reads METADATA Julia 0.x packages and version files. | Supersede | Modern Julia registries and historical discovery inputs. |
| `lib/tasks/news.rake` | Collects and ranks news links and package lists. | Retire | Package requests give a dated index ranking. |
| `lib/tasks/require.rake` | Builds direct and transitive Julia REQUIRE dependencies. | Supersede | Registry-version UUID dependency edges. |
| `lib/tasks/scour.rake` | Finds Julia repositories by name and date and caches metadata. | Supersede | Split discovery, UUID confirmation, and package module checks. |
| `log/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `public/404.html` | Static Observer browser resource for 404. | Supersede | Current static error page or JuliaPackages branding. |
| `public/422.html` | Static Observer browser resource for 422. | Supersede | Current static error page or JuliaPackages branding. |
| `public/500.html` | Static Observer browser resource for 500. | Supersede | Current static error page or JuliaPackages branding. |
| `public/apple-touch-icon-precomposed.png` | Static Observer browser resource for apple-touch-icon-precomposed. | Supersede | Current static error page or JuliaPackages branding. |
| `public/apple-touch-icon.png` | Static Observer browser resource for apple-touch-icon. | Supersede | Current static error page or JuliaPackages branding. |
| `public/favicon.ico` | Static Observer browser resource for favicon. | Supersede | Current static error page or JuliaPackages branding. |
| `public/images/logo.png` | Static Observer browser resource for logo. | Supersede | Current static error page or JuliaPackages branding. |
| `public/javascripts/autocomplete-rails.js` | Static Observer browser resource for autocomplete-rails. | Supersede | Server-rendered catalog search. |
| `public/robots.txt` | Static Observer browser resource for robots. | Supersede | Current crawler and sitemap surfaces. |
| `spec/controllers/activities_controller_spec.rb` | Observer test for activities controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/batches_controller_spec.rb` | Observer test for batches controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/blurbs_controller_spec.rb` | Observer test for blurbs controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/bots_controller_spec.rb` | Observer test for bots controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/categories_controller_spec.rb` | Observer test for categories controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/contributions_controller_spec.rb` | Observer test for contributions controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/counters_controller_spec.rb` | Observer test for counters controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/daters_controller_spec.rb` | Observer test for daters controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/dependencies_controller_spec.rb` | Observer test for dependencies controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/discourse_news_items_controller_spec.rb` | Observer test for discourse news items controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/downloads_controller_spec.rb` | Observer test for downloads controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/dummies_controller_spec.rb` | Observer test for dummies controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/errors_controller_spec.rb` | Observer test for errors controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/feeds_controller_spec.rb` | Observer test for feeds controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/github_news_items_controller_spec.rb` | Observer test for github news items controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/infos_controller_spec.rb` | Observer test for infos controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/labels_controller_spec.rb` | Observer test for labels controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/logs_controller_spec.rb` | Observer test for logs controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/models_controller_spec.rb` | Observer test for models controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/news_items_controller_spec.rb` | Observer test for news items controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/organizations_controller_spec.rb` | Observer test for organizations controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/packages_controller_spec.rb` | Observer test for packages controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/profiles_controller_spec.rb` | Observer test for profiles controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/reddit_news_items_controller_spec.rb` | Observer test for reddit news items controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/references_controller_spec.rb` | Observer test for references controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/releases_controller_spec.rb` | Observer test for releases controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/repositories_controller_spec.rb` | Observer test for repositories controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/searches_controller_spec.rb` | Observer test for searches controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/settings_controller_spec.rb` | Observer test for settings controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/stack_overflow_news_items_controller_spec.rb` | Observer test for stack overflow news items controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/statics_controller_spec.rb` | Observer test for statics controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/subscriptions_controller_spec.rb` | Observer test for subscriptions controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/trending_daily_news_items_controller_spec.rb` | Observer test for trending daily news items controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/trending_monthly_news_items_controller_spec.rb` | Observer test for trending monthly news items controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/trending_weekly_news_items_controller_spec.rb` | Observer test for trending weekly news items controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/trendings_controller_spec.rb` | Observer test for trendings controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/users_controller_spec.rb` | Observer test for users controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/versions_controller_spec.rb` | Observer test for versions controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/controllers/visits_controller_spec.rb` | Observer test for visits controller. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/factories/activities.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/batches.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/blurbs.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/bots.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/categories.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/contributions.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/counters.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/daters.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/dependencies.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/discourse_news_items.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/downloads.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/dummies.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/feeds.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/github_news_items.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/infos.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/labels.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/news_items.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/organizations.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/packages.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/profiles.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/reddit_news_items.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/references.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/releases.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/stack_overflow_news_items.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/subscriptions.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/trending_daily_news_items.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/trending_monthly_news_items.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/trending_weekly_news_items.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/users.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/versions.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/factories/visits.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/fixtures/debug_log/log_email` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/helpers/activities_helper_spec.rb` | Observer test for activities helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/batches_helper_spec.rb` | Observer test for batches helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/blurbs_helper_spec.rb` | Observer test for blurbs helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/bots_helper_spec.rb` | Observer test for bots helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/categories_helper_spec.rb` | Observer test for categories helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/contributions_helper_spec.rb` | Observer test for contributions helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/counters_helper_spec.rb` | Observer test for counters helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/daters_helper_spec.rb` | Observer test for daters helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/dependencies_helper_spec.rb` | Observer test for dependencies helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/discourse_news_items_helper_spec.rb` | Observer test for discourse news items helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/downloads_helper_spec.rb` | Observer test for downloads helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/dummies_helper_spec.rb` | Observer test for dummies helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/errors_helper_spec.rb` | Observer test for errors helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/feeds_helper_spec.rb` | Observer test for feeds helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/github_news_items_helper_spec.rb` | Observer test for github news items helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/infos_helper_spec.rb` | Observer test for infos helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/labels_helper_spec.rb` | Observer test for labels helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/logs_helper_spec.rb` | Observer test for logs helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/models_helper_spec.rb` | Observer test for models helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/news_items_helper_spec.rb` | Observer test for news items helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/organizations_helper_spec.rb` | Observer test for organizations helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/packages_helper_spec.rb` | Observer test for packages helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/profiles_helper_spec.rb` | Observer test for profiles helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/reddit_news_items_helper_spec.rb` | Observer test for reddit news items helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/references_helper_spec.rb` | Observer test for references helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/releases_helper_spec.rb` | Observer test for releases helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/repositories_helper_spec.rb` | Observer test for repositories helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/searches_helper_spec.rb` | Observer test for searches helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/settings_helper_spec.rb` | Observer test for settings helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/stack_overflow_news_items_helper_spec.rb` | Observer test for stack overflow news items helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/statics_helper_spec.rb` | Observer test for statics helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/subscriptions_helper_spec.rb` | Observer test for subscriptions helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/trending_daily_news_items_helper_spec.rb` | Observer test for trending daily news items helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/trending_monthly_news_items_helper_spec.rb` | Observer test for trending monthly news items helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/trending_weekly_news_items_helper_spec.rb` | Observer test for trending weekly news items helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/trendings_helper_spec.rb` | Observer test for trendings helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/users_helper_spec.rb` | Observer test for users helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/versions_helper_spec.rb` | Observer test for versions helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/helpers/visits_helper_spec.rb` | Observer test for visits helper. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/boot_job_spec.rb` | Observer test for boot job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/clean_job_spec.rb` | Observer test for clean job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/download_job_spec.rb` | Observer test for download job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/expand_job_spec.rb` | Observer test for expand job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/julia_job_spec.rb` | Observer test for julia job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/log_job_spec.rb` | Observer test for log job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/package_sorter_job_spec.rb` | Observer test for package sorter job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/scour_job_spec.rb` | Observer test for scour job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/jobs/update_job_spec.rb` | Observer test for update job. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/mailers/cron_log_spec.rb` | Tests or fixtures for Observer email jobs. | Retire | Email jobs are retired. |
| `spec/mailers/debug_log_spec.rb` | Tests or fixtures for Observer email jobs. | Retire | Email jobs are retired. |
| `spec/mailers/error_log_spec.rb` | Tests or fixtures for Observer email jobs. | Retire | Email jobs are retired. |
| `spec/mailers/previews/cron_log_preview.rb` | Tests or fixtures for Observer email jobs. | Retire | Email jobs are retired. |
| `spec/mailers/previews/debug_log_preview.rb` | Tests or fixtures for Observer email jobs. | Retire | Email jobs are retired. |
| `spec/mailers/previews/error_log_preview.rb` | Tests or fixtures for Observer email jobs. | Retire | Email jobs are retired. |
| `spec/models/activity_spec.rb` | Observer test for activity. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/batch_spec.rb` | Observer test for batch. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/blurb_spec.rb` | Observer test for blurb. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/bot_spec.rb` | Observer test for bot. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/category_spec.rb` | Observer test for category. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/contribution_spec.rb` | Observer test for contribution. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/counter_spec.rb` | Observer test for counter. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/dater_spec.rb` | Observer test for dater. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/dependency_spec.rb` | Observer test for dependency. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/discourse_news_item_spec.rb` | Observer test for discourse news item. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/download_spec.rb` | Observer test for download. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/dummy_spec.rb` | Observer test for dummy. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/feed_spec.rb` | Observer test for feed. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/github_news_item_spec.rb` | Observer test for github news item. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/info_spec.rb` | Observer test for info. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/label_spec.rb` | Observer test for label. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/news_item_spec.rb` | Observer test for news item. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/organization_spec.rb` | Observer test for organization. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/package_spec.rb` | Observer test for package. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/profile_spec.rb` | Observer test for profile. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/reddit_news_item_spec.rb` | Observer test for reddit news item. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/reference_spec.rb` | Observer test for reference. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/release_spec.rb` | Observer test for release. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/repository_spec.rb` | Observer test for repository. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/stack_overflow_news_item_spec.rb` | Observer test for stack overflow news item. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/subscription_spec.rb` | Observer test for subscription. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/trending_daily_news_item_spec.rb` | Observer test for trending daily news item. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/trending_monthly_news_item_spec.rb` | Observer test for trending monthly news item. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/trending_weekly_news_item_spec.rb` | Observer test for trending weekly news item. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/user_spec.rb` | Observer test for user. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/version_spec.rb` | Observer test for version. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/models/visit_spec.rb` | Observer test for visit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/rails_helper.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/requests/activities_spec.rb` | Observer test for activities. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/batches_spec.rb` | Observer test for batches. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/blurbs_spec.rb` | Observer test for blurbs. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/bots_spec.rb` | Observer test for bots. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/categories_spec.rb` | Observer test for categories. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/contributions_spec.rb` | Observer test for contributions. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/counters_spec.rb` | Observer test for counters. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/daters_spec.rb` | Observer test for daters. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/dependencies_spec.rb` | Observer test for dependencies. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/discourse_news_items_spec.rb` | Observer test for discourse news items. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/downloads_spec.rb` | Observer test for downloads. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/dummies_spec.rb` | Observer test for dummies. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/feeds_spec.rb` | Observer test for feeds. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/github_news_items_spec.rb` | Observer test for github news items. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/infos_spec.rb` | Observer test for infos. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/labels_spec.rb` | Observer test for labels. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/logs_spec.rb` | Observer test for logs. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/models_spec.rb` | Observer test for models. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/news_items_spec.rb` | Observer test for news items. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/organizations_spec.rb` | Observer test for organizations. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/packages_spec.rb` | Observer test for packages. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/profiles_spec.rb` | Observer test for profiles. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/reddit_news_items_spec.rb` | Observer test for reddit news items. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/references_spec.rb` | Observer test for references. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/releases_spec.rb` | Observer test for releases. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/repositories_spec.rb` | Observer test for repositories. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/searches_spec.rb` | Observer test for searches. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/settings_spec.rb` | Observer test for settings. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/stack_overflow_news_items_spec.rb` | Observer test for stack overflow news items. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/subscriptions_spec.rb` | Observer test for subscriptions. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/trending_daily_news_items_spec.rb` | Observer test for trending daily news items. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/trending_monthly_news_items_spec.rb` | Observer test for trending monthly news items. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/trending_weekly_news_items_spec.rb` | Observer test for trending weekly news items. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/trendings_spec.rb` | Observer test for trendings. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/users_spec.rb` | Observer test for users. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/versions_spec.rb` | Observer test for versions. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/requests/visits_spec.rb` | Observer test for visits. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/activities_routing_spec.rb` | Observer test for activities routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/batches_routing_spec.rb` | Observer test for batches routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/blurbs_routing_spec.rb` | Observer test for blurbs routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/bots_routing_spec.rb` | Observer test for bots routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/categories_routing_spec.rb` | Observer test for categories routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/contributions_routing_spec.rb` | Observer test for contributions routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/counters_routing_spec.rb` | Observer test for counters routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/daters_routing_spec.rb` | Observer test for daters routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/dependencies_routing_spec.rb` | Observer test for dependencies routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/discourse_news_items_routing_spec.rb` | Observer test for discourse news items routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/downloads_routing_spec.rb` | Observer test for downloads routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/dummies_routing_spec.rb` | Observer test for dummies routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/feeds_routing_spec.rb` | Observer test for feeds routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/github_news_items_routing_spec.rb` | Observer test for github news items routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/infos_routing_spec.rb` | Observer test for infos routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/labels_routing_spec.rb` | Observer test for labels routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/logs_routing_spec.rb` | Observer test for logs routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/models_routing_spec.rb` | Observer test for models routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/news_items_routing_spec.rb` | Observer test for news items routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/organizations_routing_spec.rb` | Observer test for organizations routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/packages_routing_spec.rb` | Observer test for packages routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/profiles_routing_spec.rb` | Observer test for profiles routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/reddit_news_items_routing_spec.rb` | Observer test for reddit news items routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/references_routing_spec.rb` | Observer test for references routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/releases_routing_spec.rb` | Observer test for releases routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/repositories_routing_spec.rb` | Observer test for repositories routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/searches_routing_spec.rb` | Observer test for searches routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/settings_routing_spec.rb` | Observer test for settings routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/stack_overflow_news_items_routing_spec.rb` | Observer test for stack overflow news items routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/subscriptions_routing_spec.rb` | Observer test for subscriptions routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/trending_daily_news_items_routing_spec.rb` | Observer test for trending daily news items routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/trending_monthly_news_items_routing_spec.rb` | Observer test for trending monthly news items routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/trending_weekly_news_items_routing_spec.rb` | Observer test for trending weekly news items routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/trendings_routing_spec.rb` | Observer test for trendings routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/users_routing_spec.rb` | Observer test for users routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/versions_routing_spec.rb` | Observer test for versions routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/routing/visits_routing_spec.rb` | Observer test for visits routing. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/spec_helper.rb` | Observer test fixture or configuration. | Retire | Preserve with its original test environment. |
| `spec/views/activities/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/activities/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/activities/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/activities/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/batches/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/batches/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/batches/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/batches/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/blurbs/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/blurbs/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/blurbs/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/blurbs/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/bots/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/bots/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/bots/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/bots/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/categories/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/categories/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/categories/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/categories/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/contributions/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/contributions/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/contributions/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/contributions/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/counters/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/counters/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/counters/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/counters/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/daters/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/daters/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/daters/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/daters/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/dependencies/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/dependencies/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/dependencies/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/dependencies/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/discourse_news_items/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/discourse_news_items/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/discourse_news_items/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/discourse_news_items/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/downloads/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/downloads/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/downloads/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/downloads/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/dummies/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/dummies/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/dummies/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/dummies/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/errors/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/errors/pardon.html.erb_spec.rb` | Observer test for pardon. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/feeds/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/feeds/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/feeds/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/feeds/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/github_news_items/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/github_news_items/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/github_news_items/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/github_news_items/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/global/autocomplete.html.erb_spec.rb` | Observer test for autocomplete. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/infos/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/infos/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/infos/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/infos/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/labels/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/labels/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/labels/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/labels/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/logs/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/logs/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/logs/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/logs/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/models/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/models/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/models/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/models/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/news_items/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/news_items/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/news_items/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/news_items/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/organizations/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/organizations/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/organizations/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/organizations/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/packages/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/packages/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/packages/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/packages/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/profiles/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/profiles/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/profiles/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/profiles/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/reddit_news_items/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/reddit_news_items/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/reddit_news_items/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/reddit_news_items/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/references/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/references/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/references/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/references/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/releases/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/releases/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/releases/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/releases/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/repositories/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/repositories/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/repositories/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/repositories/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/searches/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/searches/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/searches/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/searches/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/settings/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/settings/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/settings/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/settings/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/stack_overflow_news_items/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/stack_overflow_news_items/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/stack_overflow_news_items/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/stack_overflow_news_items/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/statics/about.html.erb_spec.rb` | Observer test for about. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/subscriptions/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/subscriptions/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/subscriptions/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/subscriptions/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_daily_news_items/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_daily_news_items/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_daily_news_items/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_daily_news_items/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_monthly_news_items/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_monthly_news_items/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_monthly_news_items/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_monthly_news_items/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_weekly_news_items/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_weekly_news_items/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_weekly_news_items/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trending_weekly_news_items/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trendings/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trendings/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/trendings/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/users/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/users/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/users/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/users/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/versions/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/versions/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/versions/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/versions/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/visits/edit.html.erb_spec.rb` | Observer test for edit. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/visits/index.html.erb_spec.rb` | Observer test for index. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/visits/new.html.erb_spec.rb` | Observer test for new. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `spec/views/visits/show.html.erb_spec.rb` | Observer test for show. | Supersede | Current tests cover surviving read behavior and import contracts. |
| `tmp/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `vendor/assets/javascripts/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `vendor/assets/stylesheets/.keep` | Empty tracked directory marker. | Retire | No product or data behavior. |
| `vendor/words.txt` | Observer vendored asset or auxiliary word list. | Retire | Current runtime has no consumer. |

</details>
