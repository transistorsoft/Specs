#!/usr/bin/env ruby
# frozen_string_literal: true

# Serves a built site on 127.0.0.1 for local testing, with ETags and 304s as GitHub Pages sends.
#
#   bundle exec ruby serve.rb [--site DIR] [--port 8765]

require 'optparse'
require 'webrick'

site = File.expand_path('_site', __dir__)
port = 8765
OptionParser.new do |o|
  o.on('--site DIR') { |v| site = File.expand_path(v) }
  o.on('--port N', Integer) { |v| port = v }
end.parse!

server = WEBrick::HTTPServer.new(BindAddress: '127.0.0.1', Port: port, DocumentRoot: site)
trap('INT') { server.shutdown }
trap('TERM') { server.shutdown }
warn "Serving #{site} at http://127.0.0.1:#{port}/"
server.start
