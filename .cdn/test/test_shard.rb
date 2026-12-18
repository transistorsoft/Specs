# frozen_string_literal: true

require_relative 'test_helper'
require 'digest/md5'

# Pod-name hashing and the paths derived from it.
class ShardTest < Minitest::Test
  # The shards trunk files these pods under (cdn.cocoapods.org, 2026-12-18): see fixtures/trunk.
  def test_known_shards_match_trunk
    assert_equal %w[f 8 e], TSCdn.shard('TSLocationManager')
    assert_equal %w[c 4 1], TSCdn.shard('TSBackgroundFetch')
    assert_equal 'all_pods_versions_f_8_e.txt', TSCdn.index_file_name('TSLocationManager')
    assert_equal 'all_pods_versions_c_4_1.txt', TSCdn.index_file_name('TSBackgroundFetch')
  end

  def test_spec_path
    assert_equal 'Specs/f/8/e/TSLocationManager/4.10.0/TSLocationManager.podspec.json',
                 TSCdn.spec_path('TSLocationManager', '4.10.0')
    assert_equal 'Specs/c/4/1/TSBackgroundFetch/4.2.1/TSBackgroundFetch.podspec.json',
                 TSCdn.spec_path('TSBackgroundFetch', Pod::Version.new('4.2.1'))
  end

  # An independent MD5 implementation of the rule, against TSCdn for names of every shape.
  def test_shard_is_first_three_hex_digits_of_md5
    names = %w[TSLocationManager TSBackgroundFetch AFNetworking Firebase a A x+y GoogleUtilities/Environment]
    names += (1..500).map { |i| "Pod#{i}" }
    names.each do |name|
      hex = Digest::MD5.hexdigest(name)
      assert_equal [hex[0], hex[1], hex[2]], TSCdn.shard(name), name
    end
  end

  # The hashing is case-sensitive, as CocoaPods' is: pod names are.
  def test_case_matters
    refute_equal TSCdn.shard('TSLocationManager'), TSCdn.shard('tslocationmanager')
  end

  # CDNSource derives the index file name from the metadata the site publishes; the two must agree.
  def test_published_metadata_produces_the_same_shards
    published = Pod::Source::Metadata.new(YAML.safe_load(TSCdn.metadata_yaml))
    assert_equal [1, 1, 1], published.prefix_lengths
    %w[TSLocationManager TSBackgroundFetch Pod42].each do |name|
      assert_equal TSCdn.shard(name), published.path_fragment(name)[0...-1]
    end
  end
end
