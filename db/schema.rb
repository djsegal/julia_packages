# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_17_021900) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "ahoy_events", force: :cascade do |t|
    t.bigint "visit_id"
    t.bigint "user_id"
    t.string "name"
    t.jsonb "properties"
    t.datetime "time", precision: nil
    t.index ["name", "time"], name: "index_ahoy_events_on_name_and_time"
    t.index ["properties"], name: "index_ahoy_events_on_properties", opclass: :jsonb_path_ops, using: :gin
    t.index ["user_id"], name: "index_ahoy_events_on_user_id"
    t.index ["visit_id"], name: "index_ahoy_events_on_visit_id"
  end

  create_table "ahoy_visits", force: :cascade do |t|
    t.string "visit_token"
    t.string "visitor_token"
    t.bigint "user_id"
    t.string "ip"
    t.text "user_agent"
    t.text "referrer"
    t.string "referring_domain"
    t.text "landing_page"
    t.string "browser"
    t.string "os"
    t.string "device_type"
    t.string "country"
    t.string "region"
    t.string "city"
    t.float "latitude"
    t.float "longitude"
    t.string "utm_source"
    t.string "utm_medium"
    t.string "utm_term"
    t.string "utm_content"
    t.string "utm_campaign"
    t.string "app_version"
    t.string "os_version"
    t.string "platform"
    t.datetime "started_at", precision: nil
    t.index ["user_id"], name: "index_ahoy_visits_on_user_id"
    t.index ["visit_token"], name: "index_ahoy_visits_on_visit_token", unique: true
  end

  create_table "categories", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "slug"
    t.integer "labels_count"
    t.index ["labels_count"], name: "index_categories_on_labels_count"
    t.index ["slug"], name: "index_categories_on_slug", unique: true
  end

  create_table "current_evidence_releases", id: false, force: :cascade do |t|
    t.bigint "package_id", null: false
    t.uuid "package_uuid", null: false
    t.text "registry", null: false
    t.text "version", null: false
    t.text "tree", null: false
    t.jsonb "julia_bounds", default: [], null: false
    t.index ["package_id"], name: "index_current_evidence_releases_on_package_id"
    t.index ["package_uuid", "registry", "version", "tree"], name: "idx_on_package_uuid_registry_version_tree_8492af59a3", unique: true
  end

  create_table "dependencies", force: :cascade do |t|
    t.bigint "depender_id", null: false
    t.bigint "dependee_id", null: false
    t.boolean "shallow"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "catalog", default: false, null: false
    t.index ["dependee_id"], name: "index_dependencies_on_dependee_id"
    t.index ["depender_id", "dependee_id"], name: "index_catalog_dependencies_on_pair", unique: true, where: "catalog"
    t.index ["depender_id"], name: "index_dependencies_on_depender_id"
  end

  create_table "evidence_passages", id: :string, force: :cascade do |t|
    t.uuid "package_uuid", null: false
    t.string "tree", null: false
    t.string "kind", null: false
    t.string "symbol"
    t.text "excerpt", null: false
    t.jsonb "locator", null: false
    t.virtual "excerpt_vector", type: :tsvector, as: "to_tsvector('english'::regconfig, excerpt)", stored: true
    t.index "lower((symbol)::text)", name: "index_evidence_passages_on_symbol"
    t.index "lower(excerpt) gin_trgm_ops", name: "index_evidence_passages_on_punctuated_excerpt", where: "((strpos(excerpt, '@'::text) > 0) OR (strpos(excerpt, '!'::text) > 0))", using: :gin
    t.index "package_uuid, ((locator ->> 'commit'::text)), ((locator ->> 'readme_blob'::text))", name: "index_evidence_passages_on_publisher_readme_coordinates", where: "(((locator ->> 'source_scope'::text) = 'verified_publisher_commit'::text) AND ((locator ->> 'review_scope'::text) = 'package_readme'::text))"
    t.index ["excerpt_vector"], name: "index_evidence_passages_on_excerpt_vector", using: :gin
    t.index ["package_uuid", "tree"], name: "index_evidence_passages_on_package_uuid_and_tree"
  end

  create_table "friendly_id_slugs", force: :cascade do |t|
    t.string "slug", null: false
    t.integer "sluggable_id", null: false
    t.string "sluggable_type", limit: 50
    t.string "scope"
    t.datetime "created_at"
    t.index ["slug", "sluggable_type", "scope"], name: "index_friendly_id_slugs_on_slug_and_sluggable_type_and_scope", unique: true
    t.index ["slug", "sluggable_type"], name: "index_friendly_id_slugs_on_slug_and_sluggable_type"
    t.index ["sluggable_type", "sluggable_id"], name: "index_friendly_id_slugs_on_sluggable_type_and_sluggable_id"
  end

  create_table "labels", force: :cascade do |t|
    t.bigint "package_id", null: false
    t.bigint "category_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "catalog_evidence"
    t.index "jsonb_to_tsvector('english'::regconfig, jsonb_path_query_array(catalog_evidence, '$[*].keyvalue()?(@.\"key\" == \"subcategory\" || @.\"key\" == \"rationale\").\"value\"'::jsonpath), '[\"string\"]'::jsonb)", name: "index_labels_on_reviewed_capability", where: "(catalog_evidence IS NOT NULL)", using: :gin
    t.index ["category_id"], name: "index_labels_on_category_id"
    t.index ["package_id"], name: "index_labels_on_package_id"
  end

  create_table "packages", force: :cascade do |t|
    t.string "name"
    t.string "description"
    t.integer "stars"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "updated", precision: nil
    t.datetime "created", precision: nil
    t.string "website"
    t.string "github_url"
    t.text "search"
    t.string "slug"
    t.boolean "registered"
    t.bigint "user_id", null: false
    t.uuid "uuid"
    t.string "repository_url"
    t.jsonb "catalog_metadata", default: {}, null: false
    t.bigint "canonical_package_id"
    t.boolean "fixture_excluded", default: false, null: false
    t.virtual "catalog_rank_vector", type: :tsvector, as: "((setweight(to_tsvector('english'::regconfig, (COALESCE(name, ''::character varying))::text), 'A'::\"char\") || setweight(to_tsvector('english'::regconfig, (COALESCE(description, ''::character varying))::text), 'B'::\"char\")) || setweight(to_tsvector('english'::regconfig, regexp_replace(\"left\"(COALESCE(search, ''::text), 65536), '[^[:space:]]{128}[^[:space:]]*'::text, ' '::text, 'g'::text)), 'D'::\"char\"))", stored: true
    t.virtual "name_vector", type: :tsvector, as: "to_tsvector('english'::regconfig, (COALESCE(name, ''::character varying))::text)", stored: true
    t.virtual "description_vector", type: :tsvector, as: "to_tsvector('english'::regconfig, (COALESCE(description, ''::character varying))::text)", stored: true
    t.index "((((catalog_metadata -> 'downloads'::text) ->> 'successful_user_requests'::text))::bigint) DESC NULLS LAST, updated DESC, id", name: "index_packages_on_request_rank", where: "((catalog_metadata ->> 'downloads'::text) IS NOT NULL)"
    t.index "(((catalog_metadata -> 'downloads'::text) ->> 'end'::text)) DESC NULLS LAST, (((catalog_metadata -> 'downloads'::text) ->> 'start'::text)) DESC NULLS LAST, ((((catalog_metadata -> 'downloads'::text) ->> 'successful_user_requests'::text))::bigint) DESC NULLS LAST, updated DESC, id", name: "index_packages_on_request_window_rank", where: "((uuid IS NOT NULL) AND (((catalog_metadata -> 'downloads'::text) ->> 'start'::text) IS NOT NULL) AND (((catalog_metadata -> 'downloads'::text) ->> 'end'::text) IS NOT NULL) AND ((((catalog_metadata -> 'downloads'::text) ->> 'successful_user_requests'::text))::bigint IS NOT NULL))"
    t.index "(((catalog_metadata -> 'downloads'::text) ->> 'end'::text)) DESC, ((((catalog_metadata #> '{downloads,trend}'::text[]) ->> 'increase'::text))::bigint) DESC, id", name: "index_packages_on_trending_window_rank", where: "((uuid IS NOT NULL) AND (((catalog_metadata -> 'downloads'::text) ->> 'start'::text) IS NOT NULL) AND (((catalog_metadata -> 'downloads'::text) ->> 'end'::text) IS NOT NULL) AND ((catalog_metadata #> '{downloads,trend}'::text[]) IS NOT NULL))"
    t.index "(((catalog_metadata -> 'downloads'::text) ->> 'end'::text))", name: "index_packages_on_download_window_end", where: "((uuid IS NOT NULL) AND (((catalog_metadata -> 'downloads'::text) ->> 'start'::text) IS NOT NULL) AND (((catalog_metadata -> 'downloads'::text) ->> 'end'::text) IS NOT NULL))"
    t.index "(((setweight(to_tsvector('english'::regconfig, (COALESCE(name, ''::character varying))::text), 'A'::\"char\") || setweight(to_tsvector('english'::regconfig, (COALESCE(description, ''::character varying))::text), 'B'::\"char\")) || setweight(to_tsvector('english'::regconfig, regexp_replace(\"left\"(COALESCE(search, ''::text), 65536), '[^[:space:]]{128}[^[:space:]]*'::text, ' '::text, 'g'::text)), 'D'::\"char\")))", name: "index_packages_on_search_vector", using: :gin
    t.index "((jsonb_path_query_array(catalog_metadata, '$.\"registrations\"[*].\"dependencies\".*.*'::jsonpath) || jsonb_path_query_array(catalog_metadata, '$.\"registrations\"[*].\"weak_dependencies\".*.*'::jsonpath)))", name: "index_packages_on_release_dependency_uuids", where: "registered", using: :gin
    t.index "((setweight(to_tsvector('simple'::regconfig, COALESCE((name)::text, ''::text)), 'A'::\"char\") || setweight(to_tsvector('simple'::regconfig, COALESCE((description)::text, ''::text)), 'B'::\"char\")))", name: "index_packages_on_shallow_search", using: :gin
    t.index "lower(((catalog_metadata #> '{source_authority,claims}'::text[]))::text) gin_trgm_ops", name: "index_packages_on_disputed_claim_text", where: "((NOT registered) AND ((catalog_metadata #>> '{source_authority,status}'::text[]) = 'unresolved'::text))", using: :gin
    t.index "lower((catalog_metadata #>> '{publisher_alias,name}'::text[]))", name: "index_packages_on_publisher_alias_name", where: "(catalog_metadata ? 'publisher_alias'::text)"
    t.index "lower((name)::text) gin_trgm_ops", name: "index_packages_on_name_trigrams", using: :gin
    t.index "lower((name)::text) gist_trgm_ops", name: "index_packages_on_nearest_name", where: "((canonical_package_id IS NULL) AND (NOT fixture_excluded))", using: :gist
    t.index "lower((name)::text)", name: "index_packages_on_lower_name"
    t.index "regexp_split_to_array(lower(regexp_replace(regexp_replace((name)::text, '([[:upper:]])([[:upper:]][[:lower:]])'::text, '\\1 \\2'::text, 'g'::text), '([[:lower:][:digit:]])([[:upper:]])'::text, '\\1 \\2'::text, 'g'::text)), '[^[:alnum:]]+'::text)", name: "index_packages_on_name_components", using: :gin
    t.index ["canonical_package_id"], name: "index_packages_on_canonical_package_id"
    t.index ["catalog_rank_vector"], name: "index_packages_on_catalog_rank_vector", using: :gin
    t.index ["id"], name: "index_packages_on_source_history", where: "(catalog_metadata ? 'source_history'::text)"
    t.index ["id"], name: "index_packages_on_unresolved_source", where: "((NOT registered) AND ((catalog_metadata #>> '{source_authority,status}'::text[]) = 'unresolved'::text))"
    t.index ["slug"], name: "index_packages_on_slug", unique: true
    t.index ["user_id"], name: "index_packages_on_user_id"
    t.index ["uuid"], name: "index_packages_on_stdlib_uuid", where: "((uuid IS NOT NULL) AND ((catalog_metadata -> 'stdlib'::text) IS NOT NULL))"
    t.index ["uuid"], name: "index_packages_on_uuid", unique: true
    t.index ["uuid"], name: "index_packages_with_release_identity_conflicts", where: "((catalog_metadata ? 'release_identity_conflicts'::text) OR ((catalog_metadata #> '{readme_source_conflict,release_project_conflict}'::text[]) IS NOT NULL))"
    t.check_constraint "canonical_package_id IS NULL OR uuid IS NULL AND canonical_package_id <> id", name: "legacy_package_alias"
  end

  create_table "readmes", force: :cascade do |t|
    t.bigint "package_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "is_empty"
    t.text "html"
    t.string "source_url"
    t.string "revision"
    t.index ["package_id"], name: "index_readmes_on_package_id"
  end

  create_table "suggestions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "package_slug"
    t.string "category_slug"
    t.string "sub_category_slug"
    t.jsonb "correction_evidence"
    t.index "((correction_evidence ->> 'uuid'::text)), category_slug, COALESCE(sub_category_slug, ''::character varying)", name: "index_suggestions_on_correction_identity", unique: true, where: "(correction_evidence IS NOT NULL)"
  end

  create_table "users", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "packages_count"
    t.string "slug"
    t.index ["packages_count"], name: "index_users_on_packages_count"
    t.index ["slug"], name: "index_users_on_slug", unique: true
  end

  add_foreign_key "current_evidence_releases", "packages", on_delete: :cascade
  add_foreign_key "dependencies", "packages", column: "dependee_id"
  add_foreign_key "dependencies", "packages", column: "depender_id"
  add_foreign_key "labels", "categories"
  add_foreign_key "labels", "packages"
  add_foreign_key "packages", "packages", column: "canonical_package_id"
  add_foreign_key "packages", "users"
  add_foreign_key "readmes", "packages"
end
