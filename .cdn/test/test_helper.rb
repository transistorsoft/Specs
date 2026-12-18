# frozen_string_literal: true

require 'minitest/autorun'
require 'fileutils'
require 'json'
require 'tmpdir'
require_relative '../lib/ts_cdn'

module CdnTestHelper
  REPO = File.expand_path('../..', __dir__)
  FIXTURES = File.expand_path('fixtures', __dir__)

  # Every <Pod>/<version>/<Pod>.podspec(.json) in the real repo, found with a plain glob rather
  # than through CocoaPods, so the tests don't grade TSCdn against its own reading of the repo.
  def repo_podspecs(repo = REPO)
    Dir.glob('*/*/*.podspec{,.json}', base: repo).sort.map do |rel|
      pod, version, = rel.split('/')
      { pod: pod, version: version, path: File.join(repo, rel) }
    end
  end

  def build_site(repo = REPO)
    out = Dir.mktmpdir('cdn-site')
    TSCdn.build(repo: repo, out: out)
    out
  end

  # A throwaway specs repo in the flat layout. `specs` maps "Pod/1.0.0" to podspec text, or to a
  # Hash for a .podspec.json.
  def make_repo(specs)
    dir = Dir.mktmpdir('cdn-repo')
    specs.each do |key, content|
      pod, version = key.split('/')
      FileUtils.mkdir_p(File.join(dir, pod, version))
      if content.is_a?(Hash)
        File.write(File.join(dir, pod, version, "#{pod}.podspec.json"), JSON.pretty_generate(content))
      else
        File.write(File.join(dir, pod, version, "#{pod}.podspec"), content)
      end
    end
    dir
  end

  def podspec(name, version, extra = '')
    <<~RUBY
      Pod::Spec.new do |s|
        s.name = '#{name}'
        s.version = '#{version}'
        s.summary = 'Fixture.'
        s.homepage = 'https://example.com'
        s.license = { :type => 'MIT' }
        s.author = { 'Fixture' => 'fixture@example.com' }
        s.source = { :http => 'https://example.com/#{name}-#{version}.zip' }
        s.ios.deployment_target = '15.0'
        #{extra}
      end
    RUBY
  end
end
