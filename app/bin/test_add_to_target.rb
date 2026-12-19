#!/usr/bin/env ruby
# add-to-target.rb の CLI 契約をサブプロセス実行で検証する。
# xcodeproj gem 必須のため make tests / precheck のチェーンには入れない (CLAUDE.md ルール 27)。
require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"
require "xcodeproj"

class AddToTargetTest < Minitest::Test
  BIN = File.expand_path("add-to-target.rb", __dir__)
  REAL_PROJ = File.expand_path("../LeafTimer.xcodeproj", __dir__)

  def with_tmp_proj
    Dir.mktmpdir do |dir|
      proj = File.join(dir, "LeafTimer.xcodeproj")
      FileUtils.cp_r(REAL_PROJ, proj)
      Dir.chdir(dir) { yield proj }
    end
  end

  def run_cli(*args)
    Open3.capture2e("ruby", BIN, *args)
  end

  # 隣接する2件の PBXBuildFile エントリを入れ替えて非正準順に乱す。
  # Issue #130 fix round 1 (I-2): 乱さずに before/after 比較を足すだけだと
  # 1回目の save で正準化されるため常に GREEN になり検証にならない。
  def perturb_canonical_order(pbxproj_path)
    lines = File.readlines(pbxproj_path)
    idx = lines.each_index.find do |i|
      lines[i] =~ /\A\t\t[0-9A-F]{24} .*isa = PBXBuildFile;/ &&
        lines[i + 1] =~ /\A\t\t[0-9A-F]{24} .*isa = PBXBuildFile;/
    end
    raise "fixture pbxproj: no adjacent PBXBuildFile lines found to perturb" unless idx
    lines[idx], lines[idx + 1] = lines[idx + 1], lines[idx]
    File.write(pbxproj_path, lines.join)
  end

  def test_adds_new_file_to_app_target
    with_tmp_proj do |proj|
      out, status = run_cli(proj, "LeafTimer/Components/PlanFixtureDummy.swift", "LeafTimer", "LeafTimer/Components")
      assert status.success?, "expected success, got: #{out}"
      assert_includes out, "added:"
      assert_includes File.read(File.join(proj, "project.pbxproj")), "PlanFixtureDummy.swift"
    end
  end

  # Issue #237: LeafTimerUITests グループは `name = path = LeafTimerUITests`・`sourceTree = "<group>"` で、
  # app / test のグループと形が違う。パスが二重にならず、既存グループに入り、UI テストの target だけに付くこと。
  UITESTS_GROUP_UUID = "C625439FB874CDB3B53716EE"

  def test_adds_new_file_to_uitest_target_inside_existing_group
    with_tmp_proj do |proj|
      groups_before = Xcodeproj::Project.open(proj).objects.grep(Xcodeproj::Project::Object::PBXGroup).size

      out, status = run_cli(proj, "LeafTimerUITests/PlanFixtureUITests.swift", "LeafTimerUITests", "LeafTimerUITests")
      assert status.success?, "expected success, got: #{out}"
      assert_includes out, "added:"

      project = Xcodeproj::Project.open(proj)
      ref = project.files.find { |f| f.display_name == "PlanFixtureUITests.swift" }
      refute_nil ref, "file ref not found in project"
      assert_equal File.join(File.dirname(proj), "LeafTimerUITests", "PlanFixtureUITests.swift"), ref.real_path.to_s
      assert_equal UITESTS_GROUP_UUID, ref.parent.uuid, "ref must live in the existing LeafTimerUITests group"
      assert_equal groups_before, project.objects.grep(Xcodeproj::Project::Object::PBXGroup).size, "no new group"

      in_target = project.targets.to_h { |t| [t.name, t.source_build_phase.files_references.include?(ref)] }
      assert_equal({ "LeafTimer" => false, "LeafTimerTests" => false, "LeafTimerUITests" => true }, in_target)
    end
  end

  def test_rerun_is_idempotent_noop
    with_tmp_proj do |proj|
      # 既に app target に attach 済みの実ファイルを使い、最初から no-op 経路に入るようにする。
      pbxproj_path = File.join(proj, "project.pbxproj")
      perturb_canonical_order(pbxproj_path)
      before = File.read(pbxproj_path)

      out, status = run_cli(proj, "LeafTimer/Components/AppLogger.swift", "LeafTimer", "LeafTimer/Components")
      assert status.success?, "expected success, got: #{out}"
      assert_includes out, "no-op"

      after = File.read(pbxproj_path)
      assert_equal before, after, "no-op 経路はファイルを一切書き換えないはず (byte-for-byte 不変)"
    end
  end

  def test_unknown_target_fails_red
    with_tmp_proj do |proj|
      out, status = run_cli(proj, "LeafTimer/Components/PlanFixtureDummy.swift", "NoSuchTarget", "LeafTimer/Components")
      refute status.success?, "expected failure for unknown target"
      assert_includes out, "target not found"
    end
  end

  def test_wrong_arity_fails_red
    out, status = run_cli("only-one-arg")
    refute status.success?
    assert_includes out, "usage:"
  end
end
