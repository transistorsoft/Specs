# frozen_string_literal: true

# Checks a built site the way `pod` will read it: served over HTTP, detected as a CDN by
# CocoaPods' own Source::Manager#cdn_url?, and read through cocoapods-core's CDNSource.

require 'cocoapods'
require 'tmpdir'
require 'webrick'
require_relative '../ts_cdn'

module TSCdn
  module Verify
    module_function

    # Serves `dir` on 127.0.0.1 for the block; yields the base URL (with a trailing slash).
    # WEBrick's file handler sends ETags and answers If-None-Match with 304, as GitHub Pages does.
    def serve(dir)
      server = WEBrick::HTTPServer.new(BindAddress: '127.0.0.1', Port: 0, DocumentRoot: dir.to_s,
                                       Logger: WEBrick::Log.new(File::NULL), AccessLog: [])
      thread = Thread.new { server.start }
      yield "http://127.0.0.1:#{server.config[:Port]}/"
    ensure
      server&.shutdown
      thread&.join
    end

    # A CDNSource with its own empty cache folder, as `pod repo add-cdn NAME URL` creates it.
    def cdn_source(url, cache_dir)
      repo = Pathname(cache_dir).join('transistorsoft')
      repo.mkpath
      repo.join('.url').write(url)
      Pod::CDNSource.new(repo)
    end

    # Returns a list of failures (empty when the site is good).
    def run(repo:, site:)
      expected = TSCdn.collect(repo)
      failures = []
      check = ->(ok, msg) { failures << msg unless ok }

      serve(site) do |url|
        manager = Pod::Source::Manager.new(Dir.mktmpdir)
        check.call(manager.cdn_url?(url), "#{url} is not detected as a CDN source by `pod`")

        Dir.mktmpdir do |cache|
          cdn = cdn_source(url, cache)
          by_pod = expected.group_by(&:name)

          check.call(cdn.pods == by_pod.keys.sort, "all_pods.txt lists #{cdn.pods.inspect}, expected #{by_pod.keys.sort.inspect}")

          by_pod.each do |name, entries|
            check.call(!cdn.search(name).nil?, "#{name}: not found by CDNSource#search")
            want = entries.map { |e| Pod::Version.new(e.version) }.sort.reverse
            got = cdn.versions(name)
            check.call(got == want, "#{name}: versions #{got.inspect}, expected #{want.inspect}")

            entries.each do |e|
              path = cdn.specification_path(name, e.version)
              check.call(File.binread(path) == e.json, "#{name} #{e.version}: served JSON differs from the conversion")
              served = Pod::Specification.from_file(path)
              check.call(served.to_hash == e.spec.to_hash, "#{name} #{e.version}: served spec differs from #{e.source_path}")
            rescue StandardError => err
              failures << "#{name} #{e.version}: #{err.message}"
            end

            missing = '0.0.0-missing'
            begin
              cdn.specification_path(name, missing)
              failures << "#{name}: a version that doesn't exist resolved"
            rescue StandardError
              nil
            end
          end

          check.call(cdn.search('TSNoSuchPod').nil?, 'a pod that does not exist was found')
          # A missing pod whose shard does exist (all_pods_versions_f_8_e.txt is served).
          sibling = absent_name_in_shard_of(by_pod.keys.min)
          check.call(cdn.search(sibling).nil?, "#{sibling}: found, but it is not in the repo")

          # `pod repo update`: re-validates every cached file with If-None-Match and reads
          # deprecated_podspecs.txt.
          begin
            cdn.update(false)
          rescue StandardError => err
            failures << "pod repo update failed: #{err.message}"
          end
        end
      end
      failures
    end

    # A pod name that hashes to the same shard as `name` but is not `name`.
    def absent_name_in_shard_of(name)
      target = TSCdn.shard(name)
      (0..).each do |i|
        candidate = "TSAbsent#{i}"
        return candidate if TSCdn.shard(candidate) == target
      end
    end
  end
end
