Rails.application.routes.draw do
  get "publisher-photos/:login", to: "publisher_photos#show", as: :publisher_photo, format: false, constraints: { login: /[a-zA-Z0-9_-]{1,39}/ }
  get "ui", to: "ui#show", format: false if Rails.env.development? || ENV["JULIAPACKAGES_PREVIEW"] == "1"

  get "api/v1/catalog.jsonl.gz", to: "catalog#bulk", format: false
  get "api/v1/catalog.sha256", to: "catalog#checksum", format: false
  get "api/v1/snapshots/:id", to: "catalog#snapshot", format: false
  get "api/v1/snapshots/:id/catalog.jsonl.gz", to: "catalog#snapshot_bulk", format: false
  get "api/v1/snapshots/:id/delta.jsonl.gz", to: "catalog#snapshot_delta", format: false
  get "api/v1/snapshots/:id/observations.json", to: "catalog#snapshot_observations", format: false
  get "api/v1/packages", to: "catalog#index"
  get "api/v1/topics", to: "categories#topics", defaults: { format: :json }
  get "api/v1/search", to: "catalog#search", defaults: { format: :json }
  get "api/v1/search/preview", to: "catalog#search_preview", defaults: { format: :json }, as: :api_v1_search_preview
  get "opensearch.xml", to: "catalog#opensearch", as: :opensearch, format: false
  get "api/v1/jump", to: "catalog#jump", defaults: { format: :json }
  get "api/v1/evidence", to: "evidence#index", defaults: { format: :json }
  get "api/v1/compare", to: "catalog#compare", defaults: { format: :json }
  get "api/v1/packages/:uuid", to: "catalog#show"
  get "packages/:uuid/example/:tree/:filename", to: "catalog#example_file", as: :package_example_file,
      constraints: { tree: /[a-f0-9]{40}/, filename: /Project\.toml|Manifest\.toml|example\.jl/ }, format: false
  get "api/v1/releases/:uuid/:registry/:version/dependents", to: "catalog#release_dependents",
      as: :api_release_dependents, defaults: { format: :json }, constraints: { version: /[^\/]+/ }, format: false
  get "api/v1/releases/:uuid/:registry/:version", to: "catalog#release", defaults: { format: :json },
      constraints: { version: /[^\/]+/ }, format: false
  get "sitemap.xml", to: "catalog#sitemap"
  get "robots.txt", to: "catalog#robots", format: false
  get "sitemap.xml.gz", to: redirect("/sitemap.xml"), format: false
  get "llms.txt", to: "catalog#llms"
  get "coverage", to: "catalog#coverage"
  get "compare", to: "catalog#compare"
  get "saved", to: "package_tools#show", defaults: { section: "saved" }, as: :saved_packages
  get "compare/selection", to: "package_tools#show", defaults: { section: "compare" }, as: :selected_packages
  get "charts", to: "package_tools#show", defaults: { section: "charts" }, as: :package_charts
  get "catalog/fields/:kind", to: "package_tools#fields", constraints: { kind: /charts|library/ },
      defaults: { format: :json }, as: :package_fields
  get "changes", to: "catalog#changes"
  get "explore", to: "explore#index", as: :explore
  get "explore/ecosystems", to: "explore#ecosystems", as: :explore_ecosystems
  get "explore/ecosystems/*owner", to: "explore#ecosystem", as: :explore_ecosystem, format: false
  get "explore/topics/:slug", to: "explore#topic", as: :explore_topic
  get "explore/weekly", to: "explore#weekly", as: :explore_weekly
  get "observations", to: "catalog#observations"
  get "releases/:uuid/:registry/:version/dependents", to: "catalog#release_dependents",
      as: :release_dependents, constraints: { version: /[^\/]+/ }, format: false
  get "releases/:uuid/:registry/:version", to: "catalog#release", as: :package_release,
      constraints: { version: /[^\/]+/ }, format: false
  resources :evidence, only: [:index, :show], controller: "evidence"
  get "api/v1/coverage", to: "catalog#coverage", defaults: { format: :json }
  get "api/v1/coverage/labels", to: "catalog#label_batches", defaults: { format: :json }, format: false

  get "p/:package_slug/correction", to: "suggestions#new", as: :package_correction
  get "p/xmlstructtools", to: "packages#xml_workspace"
  get "history", to: "packages#history", as: :package_history_index, format: false
  get "history/:name", to: "packages#history", as: :package_history, constraints: { name: /[^\/]+/ }, format: false
  resources :suggestions, only: [:index, :create]
  resources :analytics, only: [:index]

  resources :users, only: [:index, :show]
  resources :users, path: "u", as: "usrs", only: [:index, :show]

  resources :categories, only: [:index, :show]
  resources :categories, path: "c", as: "cats", only: [:index, :show]

  resources :packages, only: [:index, :show]
  resources :packages, path: "p", as: "pkgs", only: [:index, :show]

  resource :trending, controller: "trending", only: [:show]
  root to: 'trending#show'

  # For details on the DSL available within this file, see https://guides.rubyonrails.org/routing.html

end
