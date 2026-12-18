# frozen_string_literal: true

require_relative 'test_helper'

# Existing customers add this repo as a git source (`source 'https://github.com/transistorsoft/Specs.git'`).
# The CDN tooling must not change what that source contains.
class GitSourceTest < Minitest::Test
  include CdnTestHelper

  def source
    Pod::Source.new(REPO)
  end

  # The flat layout: no CocoaPods-version.yml and no Specs/ at the root. Adding either would move
  # where `pod` looks for every podspec in the git source.
  def test_layout_is_flat
    refute File.exist?(File.join(REPO, 'CocoaPods-version.yml'))
    refute File.exist?(File.join(REPO, 'Specs'))
    assert_equal [], source.metadata.prefix_lengths
  end

  # Every non-hidden root folder is a pod to `pod`; the tooling stays in hidden folders.
  def test_git_source_sees_only_the_pods
    expected = repo_podspecs.map { |s| s[:pod] }.uniq.sort
    assert_equal expected, source.pods
    root_dirs = Dir.children(REPO).select { |c| File.directory?(File.join(REPO, c)) && !c.start_with?('.') }.sort
    assert_equal expected, root_dirs
  end

  # What `pod search` and `pod repo lint` do: load every spec of every pod.
  def test_every_spec_loads_from_the_git_source
    source.pods.each do |pod|
      source.versions(pod).each { |v| assert_equal pod, source.specification(pod, v).name }
    end
    assert_equal repo_podspecs.size, source.all_specs.size
  end
end
