# frozen_string_literal: true

require_relative 'test_helper'

# The generated files, against the real repo and against fixture repos.
class BuildTest < Minitest::Test
  include CdnTestHelper

  def setup
    @site = build_site
  end

  def teardown
    FileUtils.rm_rf(@site)
  end

  def read(rel)
    File.read(File.join(@site, rel))
  end

  # --- Indexes -------------------------------------------------------------------------------

  def test_cocoapods_version_yml
    yaml = YAML.safe_load(read('CocoaPods-version.yml'))
    assert_equal({ 'min' => '1.0.0', 'last' => Pod::CORE_VERSION, 'prefix_lengths' => [1, 1, 1] }, yaml)
    # What `pod` checks to call a URL a CDN (Source::Manager#cdn_url?).
    refute_nil Pod::Source::Metadata.new(yaml).latest_cocoapods_version
    assert Pod::Source::Metadata.new(yaml).compatible?(Pod::CORE_VERSION)
  end

  def test_all_pods_lists_every_pod_folder
    expected = repo_podspecs.map { |s| s[:pod] }.uniq.sort
    assert_equal expected.map { |p| "#{p}\n" }.join, read('all_pods.txt')
  end

  def test_version_indexes_list_every_version
    by_pod = repo_podspecs.group_by { |s| s[:pod] }
    by_pod.each do |pod, specs|
      line = read(TSCdn.index_file_name(pod)).lines.map(&:chomp).find { |l| l.split('/').first == pod }
      refute_nil line, "#{pod} missing from #{TSCdn.index_file_name(pod)}"
      assert_equal specs.map { |s| s[:version] }.sort, line.split('/').drop(1), pod
    end
  end

  # The exact bytes for today's repo, so an unintended format change shows up in review.
  def test_version_index_contents
    assert_equal "TSLocationManager/4.10.0/4.9.2/4.9.3\n", read('all_pods_versions_f_8_e.txt')
    assert_equal "TSBackgroundFetch/4.2.1\n", read('all_pods_versions_c_4_1.txt')
  end

  def test_no_shard_index_without_pods
    shards = repo_podspecs.map { |s| TSCdn.index_file_name(s[:pod]) }.uniq.sort
    assert_equal shards, Dir.glob('all_pods_versions_*.txt', base: @site).sort
  end

  def test_deprecated_podspecs_exists_and_is_empty
    assert File.exist?(File.join(@site, 'deprecated_podspecs.txt'))
    assert_equal '', read('deprecated_podspecs.txt')
  end

  # --- Podspecs --------------------------------------------------------------------------------

  def test_every_podspec_is_published_at_its_shard_path
    repo_podspecs.each do |s|
      assert File.file?(File.join(@site, TSCdn.spec_path(s[:pod], s[:version]))), "#{s[:pod]} #{s[:version]}"
    end
    assert_equal repo_podspecs.size, Dir.glob('Specs/**/*.podspec.json', base: @site).size
  end

  # Every attribute of the Ruby podspec survives: the JSON loads back to the same hash.
  def test_metadata_is_preserved
    repo_podspecs.each do |s|
      original = Pod::Specification.from_file(s[:path])
      json = read(TSCdn.spec_path(s[:pod], s[:version]))
      assert_equal original.to_hash, JSON.parse(json), "#{s[:pod]} #{s[:version]}"
      assert_equal original.to_hash, Pod::Specification.from_json(json).to_hash
    end
  end

  # The fields customers depend on, spelled out.
  def test_tslocationmanager_fields
    spec = JSON.parse(read('Specs/f/8/e/TSLocationManager/4.10.0/TSLocationManager.podspec.json'))
    assert_equal 'TSLocationManager', spec['name']
    assert_equal '4.10.0', spec['version']
    assert_equal({ 'http' => 'https://github.com/transistorsoft/native-background-geolocation/releases/download/4.10.0/TSLocationManager.xcframework.zip' },
                 spec['source'])
    assert_equal({ 'TSBackgroundFetch' => ['>= 4.2.1', '< 5.0'] }, spec['dependencies'])
    assert_equal({ 'ios' => '15.0' }, spec['platforms'])
    assert_equal 'TSLocationManager.xcframework', spec['vendored_frameworks']
    assert_equal true, spec['static_framework']
    assert_equal %w[CoreLocation SystemConfiguration CoreTelephony], spec['frameworks']
    assert_equal %w[sqlite3 z c++], spec['libraries']
    assert_equal 'Commercial', spec['license']['type']
    assert_equal({ 'Transistor Software' => 'info@transistorsoft.com' }, spec['authors'])
    assert_equal({ 'LIBRARY_SEARCH_PATHS' => '$(inherited) $(TOOLCHAIN_DIR)/usr/lib/swift/$(PLATFORM_NAME)' },
                 spec['user_target_xcconfig'])
  end

  # Trunk converted the same Ruby podspec to this JSON; ours is byte-for-byte the same.
  def test_conversion_matches_trunk
    trunk = File.read(File.join(FIXTURES, 'trunk', 'TSBackgroundFetch-4.2.1.podspec.json'))
    assert_equal trunk, read('Specs/c/4/1/TSBackgroundFetch/4.2.1/TSBackgroundFetch.podspec.json')
  end

  # --- Determinism ---------------------------------------------------------------------------

  def test_two_builds_are_identical
    again = build_site
    assert_equal TSCdn.tree_digest(@site), TSCdn.tree_digest(again)
  ensure
    FileUtils.rm_rf(again) if again
  end

  # Same podspecs, written in another order with other mtimes, in another folder: same site.
  def test_build_ignores_file_order_mtimes_and_location
    copy = Dir.mktmpdir('cdn-repo-copy')
    repo_podspecs.reverse_each.with_index do |s, i|
      dest = File.join(copy, s[:pod], s[:version])
      FileUtils.mkdir_p(dest)
      FileUtils.cp(s[:path], dest)
      File.utime(Time.at(1_000_000 * (i + 1)), Time.at(1_000_000 * (i + 1)), File.join(dest, File.basename(s[:path])))
    end
    other = build_site(copy)
    assert_equal TSCdn.tree_digest(@site), TSCdn.tree_digest(other)
  ensure
    FileUtils.rm_rf([copy, other].compact)
  end

  def test_build_empties_the_output_folder
    File.write(File.join(@site, 'stale.txt'), 'old')
    TSCdn.build(repo: REPO, out: @site)
    refute File.exist?(File.join(@site, 'stale.txt'))
  end

  def test_build_does_not_touch_the_repo
    before = `git -C #{REPO} status --porcelain --ignored -- . ':!.cdn'`
    build_site.then { |d| FileUtils.rm_rf(d) }
    assert_equal before, `git -C #{REPO} status --porcelain --ignored -- . ':!.cdn'`
  end
end

# Inputs other than today's repo.
class BuildFixtureTest < Minitest::Test
  include CdnTestHelper

  def test_versions_sorted_and_pods_sharded
    repo = make_repo('Alpha/1.10.0' => podspec('Alpha', '1.10.0'), 'Alpha/1.9.0' => podspec('Alpha', '1.9.0'),
                     'Alpha/2.0.0-beta.1' => podspec('Alpha', '2.0.0-beta.1'), 'Beta/0.1.0' => podspec('Beta', '0.1.0'))
    files = TSCdn.site_files(TSCdn.collect(repo))
    assert_equal "Alpha\nBeta\n", files['all_pods.txt']
    # String order, as the official indexer writes it.
    assert_includes files[TSCdn.index_file_name('Alpha')], "Alpha/1.10.0/1.9.0/2.0.0-beta.1\n"
    assert_includes files[TSCdn.index_file_name('Beta')], "Beta/0.1.0\n"
  end

  def test_pods_sharing_a_shard_share_one_index_file
    target = TSCdn.shard('TSLocationManager')
    twin = (0..).lazy.map { |i| "Twin#{i}" }.find { |n| TSCdn.shard(n) == target }
    repo = make_repo('TSLocationManager/1.0.0' => podspec('TSLocationManager', '1.0.0'), "#{twin}/1.0.0" => podspec(twin, '1.0.0'))
    files = TSCdn.site_files(TSCdn.collect(repo))
    assert_equal [twin, 'TSLocationManager'].sort.map { |p| "#{p}/1.0.0\n" }.join, files['all_pods_versions_f_8_e.txt']
  end

  def test_json_podspec_input_is_served_as_is
    hash = Pod::Specification.from_string(podspec('Gamma', '1.0.0'), 'Gamma.podspec').to_hash
    repo = make_repo('Gamma/1.0.0' => hash)
    files = TSCdn.site_files(TSCdn.collect(repo))
    assert_equal hash, JSON.parse(files[TSCdn.spec_path('Gamma', '1.0.0')])
  end

  def test_subspecs_and_deprecation
    repo = make_repo('Old/1.0.0' => podspec('Old', '1.0.0', "s.deprecated_in_favor_of = 'New'\n  s.subspec('Core') { |c| c.source_files = 'x' }"),
                     'New/1.0.0' => podspec('New', '1.0.0'))
    files = TSCdn.site_files(TSCdn.collect(repo))
    assert_equal "#{TSCdn.spec_path('Old', '1.0.0')}\n", files['deprecated_podspecs.txt']
    assert_equal 'Old/Core', Pod::Specification.from_json(files[TSCdn.spec_path('Old', '1.0.0')]).subspecs.first.name
    assert_equal "New\nOld\n", files['all_pods.txt'] # subspecs are not pods
  end

  def test_rejects_a_podspec_in_the_wrong_version_folder
    repo = make_repo('Alpha/1.0.0' => podspec('Alpha', '1.0.1'))
    err = assert_raises(TSCdn::Error) { TSCdn.collect(repo) }
    assert_match %r{declares Alpha 1.0.1, but sits in Alpha/1.0.0/}, err.message
  end

  def test_rejects_a_podspec_in_the_wrong_pod_folder
    repo = make_repo('Alpha/1.0.0' => podspec('Beta', '1.0.0'))
    assert_raises(TSCdn::Error) { TSCdn.collect(repo) }
  end

  def test_rejects_a_broken_podspec
    repo = make_repo('Alpha/1.0.0' => "Pod::Spec.new do |s|\n  s.name = \n")
    assert_match(/does not load/, assert_raises(TSCdn::Error) { TSCdn.collect(repo) }.message)
  end

  # A non-hidden root folder is a pod to `pod`; the build refuses one that isn't.
  def test_rejects_a_stray_root_folder
    repo = make_repo('Alpha/1.0.0' => podspec('Alpha', '1.0.0'))
    FileUtils.mkdir_p(File.join(repo, 'scripts'))
    assert_match(/stray root folder/, assert_raises(TSCdn::Error) { TSCdn.collect(repo) }.message)
    FileUtils.mkdir_p(File.join(repo, 'scripts', 'lib'))
    assert_raises(Pod::Informative, TSCdn::Error) { TSCdn.collect(repo) }
  end

  def test_hidden_folders_and_root_files_are_ignored
    repo = make_repo('Alpha/1.0.0' => podspec('Alpha', '1.0.0'))
    FileUtils.mkdir_p(File.join(repo, '.cdn', 'lib'))
    File.write(File.join(repo, 'README.md'), '# hi')
    assert_equal ['Alpha'], TSCdn.collect(repo).map(&:name)
  end

  def test_refuses_an_empty_repo
    assert_raises(TSCdn::Error) { TSCdn.collect(Dir.mktmpdir) }
  end

  def test_refuses_to_write_over_the_repo
    repo = make_repo('Alpha/1.0.0' => podspec('Alpha', '1.0.0'))
    assert_raises(TSCdn::Error) { TSCdn.build(repo: repo, out: repo) }
    assert_raises(TSCdn::Error) { TSCdn.build(repo: repo, out: File.dirname(repo)) }
    assert File.exist?(File.join(repo, 'Alpha', '1.0.0', 'Alpha.podspec'))
  end
end
