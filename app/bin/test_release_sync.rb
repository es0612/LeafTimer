#!/usr/bin/env ruby
# frozen_string_literal: true

# Unit tests for the pure functions in release_sync.rb (Issue #213).
# Run: ruby bin/test_release_sync.rb
require 'minitest/autorun'
require_relative 'release_sync'

class ReleaseSyncTest < Minitest::Test
  PBXPROJ = <<~PBX
    \t\t\t\tMARKETING_VERSION = 1.6.5;
    \t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = jp.ema.LeafTimer;
    \t\t\t\tMARKETING_VERSION = 1.6.5;
  PBX

  def plan(live: '1.6.5', marketing: '1.6.5', tags: %w[v1.6.4 submitted/v1.6.5])
    ReleaseSync.plan(live: live, marketing: marketing, tags: tags)
  end

  def kinds(actions)
    actions.map { |a| a[:kind] }
  end

  # --- marketing_version ---

  def test_marketing_version_reads_single_value
    assert_equal '1.6.5', ReleaseSync.marketing_version(PBXPROJ)
  end

  def test_marketing_version_rejects_mixed_values
    text = PBXPROJ.sub('1.6.5;', '1.6.4;')
    assert_raises(ReleaseSync::Error) { ReleaseSync.marketing_version(text) }
  end

  def test_marketing_version_rejects_missing
    assert_raises(ReleaseSync::Error) { ReleaseSync.marketing_version("PRODUCT_NAME = x;\n") }
  end

  # --- next_patch ---

  def test_next_patch_of_three_parts
    assert_equal '1.6.6', ReleaseSync.next_patch('1.6.5')
  end

  def test_next_patch_of_two_parts
    assert_equal '1.7.1', ReleaseSync.next_patch('1.7')
  end

  def test_next_patch_rejects_garbage
    assert_raises(ReleaseSync::Error) { ReleaseSync.next_patch('1.6.5b') }
  end

  # --- bump_pbxproj ---

  def test_bump_replaces_every_occurrence
    out = ReleaseSync.bump_pbxproj(PBXPROJ, from: '1.6.5', to: '1.6.6')
    assert_equal 2, out.scan('MARKETING_VERSION = 1.6.6;').size
    refute_includes out, '1.6.5'
  end

  def test_bump_refuses_when_from_does_not_match
    assert_raises(ReleaseSync::Error) { ReleaseSync.bump_pbxproj(PBXPROJ, from: '1.6.4', to: '1.6.5') }
  end

  # --- plan: 配信された当日 (live == marketing) ---

  def test_released_with_submitted_tag_tags_and_bumps
    actions = plan
    assert_equal %i[tag bump], kinds(actions)
    assert_equal({ kind: :tag, tag: 'v1.6.5', from: 'submitted/v1.6.5' }, actions[0])
    assert_equal({ kind: :bump, from: '1.6.5', to: '1.6.6' }, actions[1])
  end

  def test_released_without_submitted_tag_opens_issue_instead_of_tagging
    actions = plan(tags: %w[v1.6.4])
    assert_equal %i[missing_tag bump], kinds(actions)
    assert_equal 'v1.6.5', actions[0][:tag]
  end

  def test_released_and_already_tagged_only_bumps
    assert_equal %i[bump], kinds(plan(tags: %w[v1.6.5 submitted/v1.6.5]))
  end

  # --- plan: 配信前・bump 済み ---

  def test_not_yet_released_does_nothing
    # 1.6.5 は提出準備中で、公開中はまだ 1.6.4 (v1.6.4 タグあり)
    assert_empty plan(live: '1.6.4', marketing: '1.6.5', tags: %w[v1.6.4])
  end

  def test_bumped_but_tag_forgotten_still_reports_tag
    actions = plan(live: '1.6.5', marketing: '1.6.6', tags: %w[v1.6.4])
    assert_equal %i[missing_tag], kinds(actions)
  end

  def test_marketing_behind_live_is_reported
    actions = plan(live: '1.6.5', marketing: '1.6.4', tags: %w[v1.6.5])
    assert_equal %i[marketing_behind], kinds(actions)
  end

  # --- plan: 入力の検査 (黙って何もしない、を作らない) ---

  def test_plan_rejects_empty_live_version
    assert_raises(ReleaseSync::Error) { plan(live: '') }
  end

  def test_plan_rejects_nil_live_version
    assert_raises(ReleaseSync::Error) { plan(live: nil) }
  end
end
