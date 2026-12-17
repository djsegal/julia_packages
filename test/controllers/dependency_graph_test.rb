require "test_helper"

class DependencyGraphTest < ActionDispatch::IntegrationTest
  setup do
    @root = packages(:one)
    @nodes = %w[A B C Shortcut Hidden Tail].to_h do |name|
      [name, Package.create!(name: name, slug: name.downcase, user: users(:one), fixture_excluded: name == "Hidden")]
    end
    @nodes["Root"] = @root
    %w[Root-A Root-B Root-Shortcut A-C B-C C-Shortcut Shortcut-Root Root-Hidden Hidden-Root Hidden-Tail Tail-Hidden].each do |edge|
      from, to = edge.split("-")
      Dependency.create!(depender: @nodes.fetch(from), dependee: @nodes.fetch(to), shallow: true)
    end
  end

  test "indirect lists exclude the root, direct links, hidden branches and duplicates" do
    { "required" => %w[C], "used_by" => %w[A B C] }.each do |direction, names|
      graph = DependencyGraph.new(@root, direction)
      assert graph.indirect?
      assert_equal names, graph.indirect.order(:name).pluck(:name)
      get pkg_path(@root), params: { indirect: direction }
      assert_response :success
      assert_select "h1", "Example"
      panel = direction == "required" ? "depender" : "dependee"
      assert_select "##{panel}-packages li a", count: names.length
      names.each { |name| assert_select "##{panel}-packages a[href=?]", pkg_path(@nodes.fetch(name)) }
    end
  end

  test "direct view offers one click to either indirect list and no switch on an isolated package" do
    get pkg_path(@root)
    assert_select "#depender-packages a[href=?]", pkg_path(@nodes.fetch("A"))
    assert_select "#depender-packages a[href=?]", pkg_path(@nodes.fetch("C")), count: 0
    assert_select ".dependency-panel a", text: "Indirect", count: 2
    refute DependencyGraph.new(packages(:two), "required").indirect?
  end

  test "deep links paginate indirect packages in stable name order" do
    40.times do |i|
      target = Package.create!(name: "Leaf#{i}", slug: "leaf#{i}", user: users(:one))
      Dependency.create!(depender: @nodes.fetch("C"), dependee: target, shallow: true)
    end
    get pkg_path(@root), params: { indirect: "required" }
    assert_select "#depender-packages li", count: 40
    assert_select "a[rel=next],nav[aria-label='Indirect packages'] a", text: "Next"
    get pkg_path(@root), params: { indirect: "required", page: 2 }
    assert_select "#depender-packages li", count: 1
    assert_select "nav[aria-label='Indirect packages'] a", text: "Previous"
  end
end
