#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates the static CocoaPods CDN from this specs repo.
#
#   bundle exec ruby build.rb [--repo DIR] [--out DIR]
#
# --repo defaults to the repo root (this file's parent's parent), --out to .cdn/_site.
# The output folder is deleted and rewritten. Nothing in the repo itself changes.

require 'optparse'
require_relative 'lib/ts_cdn'

repo = File.expand_path('..', __dir__)
out = File.expand_path('_site', __dir__)
OptionParser.new do |o|
  o.banner = 'usage: build.rb [--repo DIR] [--out DIR]'
  o.on('--repo DIR', 'git specs repo to read (default: this repo)') { |v| repo = File.expand_path(v) }
  o.on('--out DIR', 'site folder to write (default: .cdn/_site)') { |v| out = File.expand_path(v) }
end.parse!

begin
  files = TSCdn.build(repo: repo, out: out)
rescue TSCdn::Error => e
  warn "build.rb: #{e.message}"
  exit 1
end

specs = files.keys.grep(%r{\ASpecs/})
pods = files['all_pods.txt'].lines.size
warn "Wrote #{files.size} files to #{out}: #{pods} pods, #{specs.size} podspecs, " \
     "#{files.keys.grep(/\Aall_pods_versions_/).size} shard indexes"
warn "Site digest #{TSCdn.tree_digest(out)}"
