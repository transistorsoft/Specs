# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/ts_cdn/verify'

# The built site read over HTTP by CocoaPods' own CDN client (cocoapods-core CDNSource), the code
# `pod install` runs against https://specs.transistorsoft.com/.
class CdnSourceTest < Minitest::Test
  include CdnTestHelper

  def setup
    @site = build_site
    @cache = Dir.mktmpdir('cdn-cache')
  end

  def teardown
    FileUtils.rm_rf([@site, @cache])
  end

  def test_verify_passes_on_the_real_repo
    assert_equal [], TSCdn::Verify.run(repo: REPO, site: @site)
  end

  def test_detected_as_cdn_not_git
    TSCdn::Verify.serve(@site) do |url|
      assert Pod::Source::Manager.new(@cache).cdn_url?(url)
      assert Pod::Source::Manager.new(@cache).cdn_url?(url.chomp('/')), 'without the trailing slash'
    end
  end

  def test_every_pod_and_version_is_available
    TSCdn::Verify.serve(@site) do |url|
      cdn = TSCdn::Verify.cdn_source(url, @cache)
      repo_podspecs.group_by { |s| s[:pod] }.each do |pod, specs|
        assert_equal specs.map { |s| Pod::Version.new(s[:version]) }.sort.reverse, cdn.versions(pod)
        specs.each do |s|
          spec = cdn.specification(pod, s[:version])
          assert_equal Pod::Specification.from_file(s[:path]).to_hash, spec.to_hash
        end
      end
    end
  end

  # The resolver's view: a set per pod, highest version first.
  def test_search_returns_a_set_with_the_dependency
    TSCdn::Verify.serve(@site) do |url|
      set = TSCdn::Verify.cdn_source(url, @cache).search(Pod::Dependency.new('TSLocationManager', '~> 4.10.0'))
      refute_nil set
      assert_equal Pod::Version.new('4.10.0'), set.highest_version
      dep = set.specification.dependencies.first
      assert_equal 'TSBackgroundFetch', dep.name
      assert_equal Pod::Requirement.new('>= 4.2.1', '< 5.0'), dep.requirement
    end
  end

  def test_missing_pods
    TSCdn::Verify.serve(@site) do |url|
      cdn = TSCdn::Verify.cdn_source(url, @cache)
      assert_nil cdn.search('TSNoSuchPod')            # its shard index is a 404
      assert_nil cdn.versions('TSNoSuchPod')
      sibling = TSCdn::Verify.absent_name_in_shard_of('TSLocationManager')
      assert_nil cdn.search(sibling)                   # its shard index exists, without it
      assert_nil cdn.search('tslocationmanager')       # names are case-sensitive
      assert_nil cdn.search('AFNetworking')            # trunk's pods are not ours to answer for
    end
  end

  def test_missing_versions
    TSCdn::Verify.serve(@site) do |url|
      cdn = TSCdn::Verify.cdn_source(url, @cache)
      %w[4.9.1 4.11.0 5.0.0].each do |v|
        err = assert_raises(StandardError) { cdn.specification_path('TSLocationManager', v) }
        assert_match(/Unable to find the specification TSLocationManager \(#{Regexp.escape(v)}\)/, err.message)
      end
    end
  end

  # `pod repo update` revalidates the cached files (If-None-Match → 304) and reads
  # deprecated_podspecs.txt.
  def test_repo_update
    TSCdn::Verify.serve(@site) do |url|
      cdn = TSCdn::Verify.cdn_source(url, @cache)
      cdn.versions('TSLocationManager')
      cdn.update(false)
      assert_equal Pod::Version.new('4.10.0'), cdn.versions('TSLocationManager').first
    end
  end

  # A new release appears after `pod repo update`, as it would after a deploy.
  def test_new_version_appears_after_repo_update
    repo = make_repo('TSLocationManager/4.10.0' => podspec('TSLocationManager', '4.10.0'))
    site = build_site(repo)
    TSCdn::Verify.serve(site) do |url|
      cdn = TSCdn::Verify.cdn_source(url, @cache)
      assert_equal [Pod::Version.new('4.10.0')], cdn.versions('TSLocationManager')

      FileUtils.mkdir_p(File.join(repo, 'TSLocationManager', '4.10.1'))
      File.write(File.join(repo, 'TSLocationManager', '4.10.1', 'TSLocationManager.podspec'),
                 podspec('TSLocationManager', '4.10.1'))
      TSCdn.build(repo: repo, out: site)
      sleep 1.1 # WEBrick's ETag includes the mtime in seconds

      cdn = Pod::CDNSource.new(Pathname(@cache).join('transistorsoft')) # a later `pod` run
      cdn.update(false)
      assert_equal %w[4.10.1 4.10.0].map { |v| Pod::Version.new(v) }, cdn.versions('TSLocationManager')
    end
  ensure
    FileUtils.rm_rf([repo, site].compact)
  end

  # Why deprecated_podspecs.txt is generated even when empty: without it `pod repo update` fails.
  def test_repo_update_needs_deprecated_podspecs_txt
    File.delete(File.join(@site, 'deprecated_podspecs.txt'))
    TSCdn::Verify.serve(@site) do |url|
      cdn = TSCdn::Verify.cdn_source(url, @cache)
      cdn.versions('TSLocationManager')
      assert_raises(StandardError) { cdn.update(false) }
    end
  end

  # Without `last:`, `pod` takes the URL for a git repo and tries to clone it.
  def test_cdn_detection_needs_last
    File.write(File.join(@site, 'CocoaPods-version.yml'), "---\nmin: 1.0.0\nprefix_lengths:\n- 1\n- 1\n- 1\n")
    TSCdn::Verify.serve(@site) do |url|
      refute Pod::Source::Manager.new(@cache).cdn_url?(url)
    end
  end

  # verify.rb catches a damaged site.
  def test_verify_catches_damage
    File.write(File.join(@site, 'all_pods_versions_f_8_e.txt'), "TSLocationManager/4.10.0/4.9.2\n")
    path = File.join(@site, 'Specs/c/4/1/TSBackgroundFetch/4.2.1/TSBackgroundFetch.podspec.json')
    File.write(path, File.read(path).sub('"15.0"', '"16.0"'))
    failures = TSCdn::Verify.run(repo: REPO, site: @site)
    assert(failures.any? { |f| f.start_with?('TSLocationManager: versions') }, failures.inspect)
    assert(failures.any? { |f| f.start_with?('TSBackgroundFetch 4.2.1: served') }, failures.inspect)
  end
end
