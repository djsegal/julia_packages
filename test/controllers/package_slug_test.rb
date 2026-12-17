require "test_helper"

class PackageSlugTest < ActionDispatch::IntegrationTest
  test "Cards gets the ranked plain slug and its random URL redirects directly after later changes" do
    old_slug = "cards-f35f36b1-a540-475c-96bf-ae5c0872e23c"
    stefan = package("Cards", old_slug, "fcda22a9-0d6a-4819-86f5-13bd25ca17c4",
      stars: 46, created: "2017-01-01", repository_url: "https://github.com/StefanKarpinski/Cards.jl")
    scott = package("Cards", "cards", "a04d8b7c-1e71-4064-9bba-89a66090151d",
      stars: 0, created: "2024-01-01", repository_url: "https://github.com/scottrsm/Cards.jl")

    plan = Package.reassign_slugs(dry_run: true)
    assert_equal 2, plan.moves.size
    assert_equal old_slug, stefan.reload.slug
    assert_equal scott, Package.find_permalink("cards")
    assert_empty Package.slug_history

    Package.reassign_slugs
    assert_equal stefan, Package.find_permalink("cards")
    assert_equal "cards-a04d8b7c", scott.reload.slug
    assert_redirects_once old_slug, "cards", stefan
    get "/p/#{old_slug}"
    assert_response :moved_permanently
    assert_redirected_to "/p/cards"
    follow_redirect!
    assert_response :success

    stefan.update!(name: "PlayingCards")
    Package.reassign_slugs
    assert_redirects_once old_slug, "playingcards", stefan
    assert_redirects_once "cards", "playingcards", stefan
    assert_equal scott, Package.find_permalink("cards-a04d8b7c")
    assert_empty Package.reassign_slugs.moves
  end

  test "General ranks ahead of other registrations, which rank ahead of unregistered namesakes" do
    popular = package("Shared", "shared", "30000000-0000-4000-8000-000000000001", stars: 900,
      catalog_metadata: { downloads: { successful_user_requests: 600_000 } })
    alternate = package("Shared", "shared-old-alt", "20000000-0000-4000-8000-000000000001",
      registered: true, stars: 500)
    general = package("Shared", "shared-old-general", "10000000-0000-4000-8000-000000000001",
      registered: true, catalog_metadata: { registrations: [{ registry: { uuid: "23338594-aafe-5451-b93e-139f81909106" } }] })

    plan = Package.reassign_slugs
    assert_equal 2, plan.registered_cases
    assert_equal 2, plan.registered_resolved
    assert_equal general, Package.find_permalink("shared")
    assert_equal "shared-20000000", alternate.reload.slug
    assert_equal "shared-30000000", popular.reload.slug
    assert_redirects_once "shared-old-general", "shared", general

    general.update!(registered: false, catalog_metadata: {})
    Package.reassign_slugs
    assert_equal alternate, Package.find_permalink("shared")
  end

  test "requests, stars, creation, and UUID break ties in that order" do
    old = package("Dice", "dice", "30000000-0000-4000-8000-000000000001", stars: 5, created: "2012-01-01")
    newer = package("Dice", "dice-old-newer", "20000000-0000-4000-8000-000000000001", stars: 6, created: "2018-01-01")
    assert_equal 2, Package.reassign_slugs.moves.size
    assert_equal newer, Package.find_permalink("dice")

    old.update!(catalog_metadata: { downloads: { successful_user_requests: 1 } })
    Package.reassign_slugs
    assert_equal old, Package.find_permalink("dice")

    old.update!(stars: 6, catalog_metadata: {})
    assert_empty Package.reassign_slugs.moves
    newer.update!(created: old.created)
    Package.reassign_slugs
    assert_equal newer, Package.find_permalink("dice")
    assert_redirects_once "dice-old-newer", "dice", newer
  end

  test "a UUID prefix collision extends the suffix and preserves an unrelated URL" do
    winner = package("Chess", "chess", "01000000-0000-4000-8000-000000000001", stars: 10)
    loser = package("Chess", "chess-random", "aaaaaaaa-1000-4000-8000-000000000001")
    unrelated = package("Chess-aaaaaaaa", "chess-aaaaaaaa", "02000000-0000-4000-8000-000000000001")

    Package.reassign_slugs
    assert_equal winner, Package.find_permalink("chess")
    assert_equal unrelated, Package.find_permalink("chess-aaaaaaaa")
    assert_equal "chess-aaaaaaaa1", loser.reload.slug
    assert_redirects_once "chess-random", "chess-aaaaaaaa1", loser
    assert_empty Package.reassign_slugs.moves
  end

  test "a reviewed alias keeps its target when a different package claims the name" do
    original = packages(:one)
    Package.create!(name: "BoardGames", slug: "boardgames", user: original.user, canonical_package: original)
    namesake = package("BoardGames", "boardgames-old", "22222222-0000-4000-8000-000000000001", registered: true)

    plan = Package.reassign_slugs
    assert_equal 1, plan.registered_cases
    assert_equal 0, plan.registered_resolved
    assert_equal "boardgames-22222222", namesake.reload.slug
    assert_redirects_once "boardgames", "example", original
    assert_redirects_once "boardgames-old", "boardgames-22222222", namesake
  end

  test "a reviewed plain alias becomes canonical and keeps its reviewed owner after a rename" do
    target = package("BoardGames", "boardgames-old", "22222222-0000-4000-8000-000000000001", registered: true)
    historical = Package.create!(name: target.name, slug: "boardgames", user: target.user, canonical_package: target)

    plan = Package.reassign_slugs
    assert_equal 1, plan.registered_resolved
    assert_equal "boardgames", target.reload.slug
    assert_nil historical.reload.slug
    assert_redirects_once "boardgames-old", "boardgames", target

    target.update!(name: "Tabletop")
    other = package("BoardGames", "boardgames-other", "33333333-0000-4000-8000-000000000001", registered: true)
    Package.reassign_slugs
    assert_redirects_once "boardgames", "tabletop", target
    assert_redirects_once "boardgames-old", "tabletop", target
    assert_equal "boardgames-33333333", other.reload.slug
    assert_empty Package.reassign_slugs.moves
  end

  test "a fresh import resolves a promoted UUID suffix only when unambiguous" do
    target = package("Cards", "cards", "1234abcd-1000-4000-8000-000000000001")
    assert_redirects_once "cards-1234abcd", "cards", target
    assert_nil Package.find_permalink("other-1234abcd")
    assert_nil Package.find_permalink("cards-1234abc")
    package("Cards", "cards-1234abcd2", "1234abcd-2000-4000-8000-000000000001")
    assert_nil Package.find_permalink("cards-1234abcd")
    assert_redirects_once "cards-1234abcd1", "cards", target
    other = package("Other", "cards-1234abcd1", "abcd1234-1000-4000-8000-000000000001")
    assert_equal other, Package.find_permalink("cards-1234abcd1")
    Package.slug_history.insert_all!([{ slug: "cards-1234abcd10", sluggable_id: other.id }])
    assert_equal other, Package.find_permalink("cards-1234abcd10")
    target.update_column(:fixture_excluded, true)
    assert_nil Package.find_permalink("cards-1234abcd100")
  end

  private

  def package(name, slug, uuid, **attributes)
    Package.create!(name: name, slug: slug, uuid: uuid, user: users(:one), **attributes)
  end

  def assert_redirects_once(from, to, target)
    get "/p/#{from}.json", params: { section: "tests" }
    assert_response :moved_permanently
    assert_redirected_to "/p/#{to}.json?section=tests"
    follow_redirect!
    assert_response :success
    assert_equal target.id, response.parsed_body.fetch("id")
    assert_equal target, Package.find_permalink(from)
  end
end
