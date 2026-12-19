# frozen_string_literal: true

# Pure helpers for release-sync (Issue #213). Kept free of I/O so they can be
# unit-tested (see test_release_sync.rb). The CLI glue lives in
# bin/release-sync.rb, and the GitHub side (tag push / PR / issue) lives in
# .github/workflows/release-sync.yml.
#
# Why this exists: after each App Store release, the `v<ver>` tag and the bump
# of MARKETING_VERSION to the next patch were done by hand in the next triage
# (1.6.2: 9 days later, 1.6.3: about 14 hours later). Until the bump lands, any
# merge that touches app/ makes Xcode Cloud upload a build of the already
# approved version, which ASC rejects with ITMS-90186 / 90062.
module ReleaseSync
  class Error < StandardError; end

  VERSION = /\A\d+(?:\.\d+){1,2}\z/
  MARKETING = /MARKETING_VERSION = ([^;]+);/

  module_function

  # The single MARKETING_VERSION in project.pbxproj. Mixed values (one target
  # bumped, another not) or none at all are errors, never a guess.
  def marketing_version(pbxproj)
    values = pbxproj.scan(MARKETING).flatten.map(&:strip).uniq
    raise Error, 'MARKETING_VERSION が pbxproj に無い' if values.empty?
    raise Error, "MARKETING_VERSION が揃っていない: #{values.join(', ')}" if values.size > 1

    check_version!(values.first, 'MARKETING_VERSION')
  end

  # 1.6.5 -> 1.6.6, 1.7 -> 1.7.1
  def next_patch(version)
    check_version!(version, 'version')
    major, minor, patch = version.split('.').map(&:to_i)
    "#{major}.#{minor}.#{(patch || 0) + 1}"
  end

  def bump_pbxproj(pbxproj, from:, to:)
    actual = marketing_version(pbxproj)
    raise Error, "MARKETING_VERSION は #{actual} で、#{from} ではない" unless actual == from

    pbxproj.gsub("MARKETING_VERSION = #{from};", "MARKETING_VERSION = #{to};")
  end

  # What to do today. Returns an ordered list of actions:
  #   { kind: :tag, tag: 'v1.6.5', from: 'submitted/v1.6.5' }  tag the submitted commit
  #   { kind: :missing_tag, tag: 'v1.6.5' }                     no submitted/ tag: ask a person
  #   { kind: :bump, from: '1.6.5', to: '1.6.6' }               open the bump PR
  #   { kind: :marketing_behind, live: '1.6.5', marketing: '1.6.4' }
  # An empty list means "nothing to do" (not yet released, or already done).
  def plan(live:, marketing:, tags:)
    check_version!(live.to_s, 'App Store の公開中バージョン')
    check_version!(marketing.to_s, 'MARKETING_VERSION')

    actions = []
    tag = "v#{live}"
    submitted = "submitted/#{tag}"
    unless tags.include?(tag)
      actions << if tags.include?(submitted)
                   { kind: :tag, tag: tag, from: submitted }
                 else
                   { kind: :missing_tag, tag: tag }
                 end
    end

    live_v = Gem::Version.new(live)
    marketing_v = Gem::Version.new(marketing)
    if marketing_v == live_v
      actions << { kind: :bump, from: marketing, to: next_patch(marketing) }
    elsif marketing_v < live_v
      actions << { kind: :marketing_behind, live: live, marketing: marketing }
    end
    actions
  end

  def check_version!(value, label)
    raise Error, "#{label} が読めない: #{value.inspect}" unless value.is_a?(String) && value.match?(VERSION)

    value
  end
end
