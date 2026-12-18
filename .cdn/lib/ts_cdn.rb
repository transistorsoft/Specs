# frozen_string_literal: true

# Builds a static CocoaPods CDN source from this git specs repo.
#
# The layout is the one cocoapods-core's CDNSource reads (lib/cocoapods-core/cdn_source.rb,
# 1.16.2) and the one cdn.cocoapods.org publishes (Scripts/create_pods_and_versions_index.rb):
#
#   CocoaPods-version.yml                     min / last / prefix_lengths. `last` must be present,
#                                             or `pod` treats the URL as a git repo
#                                             (cocoapods/sources_manager.rb, #cdn_url?).
#   all_pods.txt                              every pod name, one per line
#   all_pods_versions_<a>_<b>_<c>.txt         one line per pod in that shard: Pod/1.0.0/1.1.0
#   deprecated_podspecs.txt                   paths of deprecated podspecs (may be empty, but must
#                                             exist: `pod repo update` reads it)
#   Specs/<a>/<b>/<c>/<Pod>/<ver>/<Pod>.podspec.json
#
# <a>/<b>/<c> are the first three hex digits of MD5(pod name): prefix_lengths [1, 1, 1], as
# trunk. The git repo itself stays flat (<Pod>/<ver>/<Pod>.podspec) and is read here through
# CocoaPods' own Pod::Source, so the CDN serves exactly what the git source serves.

require 'cocoapods-core'
require 'digest/md5'
require 'digest/sha2'
require 'fileutils'
require 'json'
require 'pathname'

module TSCdn
  PREFIX_LENGTHS = [1, 1, 1].freeze
  # `min` as trunk. `last` is only read by TrunkSource (the "CocoaPods X is available" notice),
  # but #cdn_url? requires it, so it carries the cocoapods-core release that built the site.
  MIN_COCOAPODS = '1.0.0'

  class Error < StandardError; end

  # One podspec as published: where it came from, and the JSON the CDN serves.
  Entry = Struct.new(:name, :version, :source_path, :spec, :json, keyword_init: true)

  module_function

  def metadata
    @metadata ||= Pod::Source::Metadata.new('min' => MIN_COCOAPODS, 'last' => Pod::CORE_VERSION,
                                            'prefix_lengths' => PREFIX_LENGTHS)
  end

  # ['f', '8', 'e'] for TSLocationManager. CocoaPods' own implementation (Source::Metadata#path_fragment).
  def shard(pod_name)
    metadata.path_fragment(pod_name)[0...-1]
  end

  def index_file_name(pod_name)
    "all_pods_versions_#{shard(pod_name).join('_')}.txt"
  end

  def spec_path(pod_name, version)
    File.join('Specs', *shard(pod_name), pod_name, version.to_s, "#{pod_name}.podspec.json")
  end

  def metadata_yaml
    lines = ['---', "min: #{metadata.minimum_cocoapods_version}", "last: #{metadata.latest_cocoapods_version}",
             'prefix_lengths:']
    lines.concat(PREFIX_LENGTHS.map { |n| "- #{n}" })
    lines.join("\n") + "\n"
  end

  # Every podspec in the git repo at `repo`, read the way `pod` reads a git source. Raises on
  # anything the CDN can't serve faithfully: a folder whose podspec names another pod or version,
  # a spec that doesn't load, a pod folder with no versions.
  def collect(repo)
    repo = Pathname(repo).expand_path
    if repo.join('CocoaPods-version.yml').exist? || repo.join('Specs').exist?
      raise Error, "#{repo} has a CocoaPods-version.yml or Specs/ folder; this tool expects the flat layout"
    end

    source = Pod::Source.new(repo)
    entries = source.pods.flat_map do |name|
      versions = source.versions(name)
      raise Error, "#{name}/ holds no version folders; a stray root folder reads as a pod" if versions.nil? || versions.empty?

      versions.map { |version| load_entry(source, repo, name, version) }
    end
    raise Error, "no podspecs found in #{repo}" if entries.empty?

    entries.sort_by { |e| [e.name, Pod::Version.new(e.version)] }
  end

  def load_entry(source, repo, name, version)
    path = source.specification_path(name, version)
    spec = begin
      Pod::Specification.from_file(path)
    rescue StandardError => e
      raise Error, "#{path.relative_path_from(repo)} does not load: #{e.message}"
    end
    unless spec.name == name && spec.version.to_s == version.to_s
      raise Error, "#{path.relative_path_from(repo)} declares #{spec.name} #{spec.version}, " \
                   "but sits in #{name}/#{version}/"
    end

    json = spec.to_pretty_json
    json += "\n" unless json.end_with?("\n")
    roundtrip = Pod::Specification.from_json(json, path.to_s)
    unless roundtrip.to_hash == spec.to_hash
      raise Error, "#{path.relative_path_from(repo)} changes when converted to JSON"
    end

    Entry.new(name: name, version: version.to_s, source_path: path.relative_path_from(repo).to_s,
              spec: spec, json: json)
  end

  # Relative path => content, for every file of the site. Pure: same entries, same hash.
  def site_files(entries)
    files = {}
    files['CocoaPods-version.yml'] = metadata_yaml

    by_pod = entries.group_by(&:name)
    pods = by_pod.keys.sort
    files['all_pods.txt'] = lines(pods)

    # As the official indexer: pods sorted by name, each pod's versions sorted as strings.
    # CocoaPods sorts versions itself (CDNSource#versions), so the order is only for stable output.
    pods.group_by { |pod| index_file_name(pod) }.sort.each do |file, shard_pods|
      files[file] = lines(shard_pods.sort.map { |pod| ([pod] + by_pod[pod].map(&:version).sort).join('/') })
    end

    entries.each { |e| files[spec_path(e.name, e.version)] = e.json }

    deprecated = entries.select { |e| e.spec.deprecated? }.map { |e| spec_path(e.name, e.version) }.sort
    files['deprecated_podspecs.txt'] = lines(deprecated)

    files['index.html'] = index_html(by_pod)
    files.sort.to_h
  end

  def lines(items)
    items.map { |i| "#{i}\n" }.join
  end

  def index_html(by_pod)
    rows = by_pod.keys.sort.map do |pod|
      latest = by_pod[pod].map { |e| Pod::Version.new(e.version) }.max
      "    <li><code>#{pod}</code> #{latest} (#{by_pod[pod].size} versions)</li>"
    end
    <<~HTML
      <!DOCTYPE html>
      <html lang="en">
      <head>
        <meta charset="utf-8">
        <title>Transistor Software CocoaPods specs</title>
      </head>
      <body>
        <h1>Transistor Software CocoaPods specs</h1>
        <p>A CocoaPods CDN source. Add both lines to the top of your <code>Podfile</code>:</p>
        <pre>source 'https://specs.transistorsoft.com/'
      source 'https://cdn.cocoapods.org/'</pre>
        <ul>
      #{rows.join("\n")}
        </ul>
        <p>Source: <a href="https://github.com/transistorsoft/Specs">github.com/transistorsoft/Specs</a>. Contact: info@transistorsoft.com</p>
      </body>
      </html>
    HTML
  end

  # Writes the site into `out`, which is emptied first. Returns the file map.
  def build(repo:, out:)
    files = site_files(collect(repo))
    out = Pathname(out).expand_path
    if Pathname(repo).expand_path == out || Pathname(repo).expand_path.to_s.start_with?("#{out}/")
      raise Error, "refusing to empty #{out}: it contains the specs repo"
    end

    FileUtils.rm_rf(out)
    files.each do |rel, content|
      path = out.join(rel)
      FileUtils.mkdir_p(path.dirname)
      File.binwrite(path, content)
    end
    files
  end

  # SHA-256 over every file's path and bytes: equal digests, equal sites.
  def tree_digest(dir)
    dir = Pathname(dir)
    digest = Digest::SHA256.new
    Dir.glob('**/*', File::FNM_DOTMATCH, base: dir.to_s).sort.each do |rel|
      path = dir.join(rel)
      next unless path.file?

      digest << rel << "\0" << File.binread(path) << "\0"
    end
    digest.hexdigest
  end
end
