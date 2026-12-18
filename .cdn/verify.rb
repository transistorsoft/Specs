#!/usr/bin/env ruby
# frozen_string_literal: true

# Validates a built site before it is deployed: serves it on 127.0.0.1 and reads every pod and
# version back through CocoaPods' own CDN client, comparing each with the git repo's podspec.
#
#   bundle exec ruby verify.rb [--repo DIR] [--site DIR]

require 'optparse'
require_relative 'lib/ts_cdn/verify'

repo = File.expand_path('..', __dir__)
site = File.expand_path('_site', __dir__)
OptionParser.new do |o|
  o.banner = 'usage: verify.rb [--repo DIR] [--site DIR]'
  o.on('--repo DIR') { |v| repo = File.expand_path(v) }
  o.on('--site DIR') { |v| site = File.expand_path(v) }
end.parse!

failures = TSCdn::Verify.run(repo: repo, site: site)
if failures.empty?
  warn "verify.rb: OK, #{site} serves every pod and version in #{repo}"
else
  failures.each { |f| warn "verify.rb: FAIL #{f}" }
  exit 1
end
