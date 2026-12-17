require "test_helper"

class CatalogMcpTest < ActiveSupport::TestCase
  def setup
    worker = Module.new
    load File.expand_path("../../bin/catalog_mcp.rb", __dir__), worker
    @client = Object.new.extend(worker)
    @client.define_singleton_method(:read_catalog) { |path, query| { "path" => path, "query" => query } }
    @release = { "uuid" => "12345678-1234-1234-1234-123456789abc", "registry" => "23338594-aafe-5451-b93e-139f81909106",
                 "version" => "2.0.0+1", "tree" => "b" * 40, "compare_version" => "1.0.0", "compare_tree" => "a" * 40 }
    @stored = @release.merge("comparison_snapshot" => "c" * 64)
  end

  test "release tool preserves the snapshot and tree coordinates separately from current runtime queries" do
    schema = @client.send(:tool_list).find { |tool| tool[:name] == "get_release" }
    assert_includes schema.dig(:inputSchema, :properties).keys, "comparison_snapshot"
    [@stored, @release.merge("julia_version" => "1.13.5")].each do |args|
      result = request_release(args).fetch(:result)
      assert_equal "/api/v1/releases/#{args['uuid']}/#{args['registry']}/2.0.0+1", result.dig(:structuredContent, "path")
      assert_equal args.except("uuid", "registry", "version"), result.dig(:structuredContent, "query")
      assert_equal result[:structuredContent], JSON.parse(result[:content].first[:text])
    end
  end

  test "stored comparisons reject partial pins and mixed runtime filters" do
    %w[tree compare_tree compare_version].each do |key|
      assert_equal(-32602, request_release(@stored.except(key)).dig(:error, :code))
    end
    %w[tree compare_tree comparison_snapshot compare_version julia_version platform].each do |key|
      assert_equal(-32602, request_release(@stored.merge(key => "invalid")).dig(:error, :code))
    end
  end

  private

  def request_release(args)
    @client.send(:dispatch, "jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
                     "params" => { "name" => "get_release", "arguments" => args })
  end
end
