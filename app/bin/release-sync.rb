#!/usr/bin/env ruby
# frozen_string_literal: true

# release-sync: App Store で配信された版を見て、今日やること (タグ・bump PR・issue) を出す。
#
# Issue #213。毎朝 .github/workflows/release-sync.yml が呼ぶ。GitHub への書き込み
# (タグの push・PR・issue) は workflow 側で行い、このスクリプトは読むだけ (bump は
# 作業ツリーの pbxproj を書き換えるだけ)。
#
# Usage:
#   ruby bin/release-sync.rb plan [--live 1.6.5]   # 今日やることを JSON で出す
#                                                  # --live が無ければ iTunes Lookup を読む
#   ruby bin/release-sync.rb bump <from> <to>      # pbxproj の MARKETING_VERSION を書き換える
#
# Exit code 0 = 成功 (やることが無いときも 0。stdout の actions が空)、
#           2 = 入力が読めない (Lookup に届かない・版が揃っていない等)。
#           黙って「やることなし」にしない。

require 'json'
require 'net/http'
require 'open3'
require 'uri'
require_relative 'release_sync'

REPO_ROOT = File.expand_path('../..', __dir__) # app/bin -> app -> repo root
PBXPROJ = File.join(REPO_ROOT, 'app', 'LeafTimer.xcodeproj', 'project.pbxproj')
LOOKUP = 'https://itunes.apple.com/lookup?bundleId=jp.ema.LeafTimer&country=jp'

def fetch_live_version
  res = Net::HTTP.get_response(URI(LOOKUP))
  raise ReleaseSync::Error, "iTunes Lookup が HTTP #{res.code} を返した" unless res.is_a?(Net::HTTPSuccess)

  results = JSON.parse(res.body).fetch('results', [])
  raise ReleaseSync::Error, 'iTunes Lookup の results が空' if results.empty?

  results.first['version']
end

def git_tags
  out, status = Open3.capture2('git', '-C', REPO_ROOT, 'tag', '-l')
  raise ReleaseSync::Error, 'git tag -l が失敗した' unless status.success?

  out.split("\n")
end

def run_plan(args)
  live = args[args.index('--live') + 1] if args.include?('--live')
  live ||= fetch_live_version
  marketing = ReleaseSync.marketing_version(File.read(PBXPROJ))
  actions = ReleaseSync.plan(live: live, marketing: marketing, tags: git_tags)
  puts JSON.pretty_generate(live: live, marketing: marketing, actions: actions)
end

def run_bump(args)
  from, to = args
  raise ReleaseSync::Error, 'usage: release-sync.rb bump <from> <to>' unless from && to

  ReleaseSync.check_version!(to, 'to')
  File.write(PBXPROJ, ReleaseSync.bump_pbxproj(File.read(PBXPROJ), from: from, to: to))
  puts "✅ MARKETING_VERSION #{from} → #{to}"
end

begin
  case ARGV.first
  when 'plan' then run_plan(ARGV.drop(1))
  when 'bump' then run_bump(ARGV.drop(1))
  else
    warn 'usage: release-sync.rb plan [--live <ver>] | bump <from> <to>'
    exit 2
  end
rescue ReleaseSync::Error, JSON::ParserError, SocketError, SystemCallError, Timeout::Error => e
  warn "❌ release-sync failed: #{e.message}"
  exit 2
end
