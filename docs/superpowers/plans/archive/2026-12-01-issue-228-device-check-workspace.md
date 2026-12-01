# #228 実機テストの仕組みを LeafTimer で使えるようにし、#223・#216 を実機で確かめる Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** グローバルスキル `ios-device-check` の `device-check.sh` で LeafTimer（CocoaPods workspace）の UI テストを実機で回せるようにし、#223・#216 をペアリング済みの iPhone で確かめる。

**Architecture:** スクリプトに省略可能な引数（`--workspace` / `--setup` / `--copy`）を足し、今の使い方は変えない。LeafTimer には UI テストのターゲットと専用の共有 scheme を足し、`make tests` と CI の対象には入れない。実機での実行はロック解除が要るので、コントローラが行う。

**Tech Stack:** bash、xcodebuild / devicectl、XCUITest、xcodeproj gem 1.28.1、ViewInspector 0.10.3

**Spec:** `docs/superpowers/specs/2026-12-01-issue-228-device-check-workspace.md`

## Global Constraints

- スクリプト: `/Users/shinya/.claude/skills/ios-device-check/device-check.sh`（git 管理外）。変更前に同じフォルダへ `device-check.sh.bak-2026-12-01` を残す。新しい引数を省略したときの動きは今と同じ
- 識別子（アプリ側に足す。値はこのとおり）:
  - 歯車ボタン `timer.settingsButton`（`TimerView.swift` の `gearshape.fill` の Button）
  - 残り時間 `timer.remainingTime`（`TimerView.swift` の `getDisplayedTime()` の Text）
  - 作業時間の Picker `settings.workingTimePicker`（`TimerSettingsSection.swift`）
  - 評価ボタン `settings.reviewAppButton`（`AboutSettingsSection.swift` の `settings.review_app` の Button）
  - 設定の完了ボタン `settings.doneButton`（`EnhancedSettingView.swift` の `settings.done`）
- UI テストのターゲット: 名前 `LeafTimerUITests`、productType `com.apple.product-type.bundle.ui-testing`、`PRODUCT_BUNDLE_IDENTIFIER = jp.ema.LeafTimerUITests`、`DEVELOPMENT_TEAM = UUD4WPFJTD`、`TEST_TARGET_NAME = LeafTimer`、Deployment target はアプリと同じ
- 共有 scheme `LeafTimerDeviceChecks`（`app/LeafTimer.xcodeproj/xcshareddata/xcschemes/LeafTimerDeviceChecks.xcscheme`）: Build は `LeafTimer`、Test は `LeafTimerUITests` だけ。既存の scheme `LeafTimer` は変えない
- UI テストの起動引数: `-hasSeenOnboarding YES -HideAds -AppleLanguages (ja) -AppleLocale ja_JP`（言語を ja に固定する。選ぶ文言は `30分`）
- 許可のダイアログは拒否側だけを押す。ATT の実際のボタン名は ja `アプリにトラッキングしないように要求`、en `Ask App Not to Track`（ほかは `許可しない` / `Don’t Allow`）。ダイアログは電話のシステム言語で出る（`-AppleLanguages` では変わらない）ので、述語で ja・en の両方に一致させる。位置での fallback は付けない。`addUIInterruptionMonitor` ＋ 起動直後に `timer.remainingTime` を押す（`app.tap()` は中央の START を押してしまう）
- 基準（`c4005df`）: `make tests` は `Executed 286 tests, with 2 tests skipped and 0 failures`。UI テストはこの数に入れない
- ビルドとテストは `cd /Users/shinya/workspace/claude/LeafTimer/app && …`。成否は `** TEST SUCCEEDED **` / `** BUILD SUCCEEDED **` の有無で見る（CLAUDE.md ルール 1）。subagent は Bash の timeout を 600000 にし、make を background で回さない

## Review Focus

1. **HiraganaMatchingGame の今の使い方**: 新しい引数なしの `build` が今と同じに通る → Task 1 `HMG の build（今の引数）` を 2 回（Task 1 の最後と Task 4 の後）
2. **壊れた入力**: `--copy` の元が無い／コピー先が無い／`--setup` が失敗する、で `ERROR:` を出して 0 以外で終わり、ビルドに進まない → Task 1 の失敗系 3 件
3. **`.dev` の置き換えが UI テストの ID に及ばない**: `jp.ema.LeafTimerUITests` は置き換わらない → Task 4 で worktree の pbxproj を grep
4. **`make tests` に UI テストが混ざらない**: 件数が Task 2 の後の数のまま → Task 3 の `make tests`
5. **端末の言語**: 起動引数で ja に固定するので、電話の言語が en でも同じ文言で選べる → Task 3 の起動引数（Global Constraints）

---

### Task 1: `device-check.sh` に `--workspace` / `--setup` / `--copy` を足す

**Files:**
- Modify: `/Users/shinya/.claude/skills/ios-device-check/device-check.sh`（バックアップ `device-check.sh.bak-2026-12-01` を先に作る）
- Modify: `/Users/shinya/.claude/skills/ios-device-check/SKILL.md`（Workflow に LeafTimer の例 1 つ、Status に 2 つ目のアプリの記録の欄）

**Interfaces:**
- Produces（Task 4 が使う）:
  - `build … --workspace app/LeafTimer.xcworkspace`: `build-for-testing` を `-workspace "$SRC/<path>"` で実行。`run` も `config.env` の `WORKSPACE` を見て `-workspace` を使う。`--project` は必須のまま（pbxproj の置き換えに使う）
  - `build … --setup "cd app && bundle exec pod install"`: ID の置き換えと `--inject` / `--copy` の後、ビルドの前に `$SRC` で `bash -c` 実行。0 以外なら `die "setup failed …"`。ログは `$WORK/setup.log`
  - `build … --copy <絶対パス>:<worktree 相対ディレクトリ>`（複数可）: 元のファイルが無い・コピー先のディレクトリが無い、なら `die`

- [ ] **Step 1: バックアップを作り、`bash -n` が通ることを確かめる**
- [ ] **Step 2: 実装する**（引数の解析、`config.env` に `WORKSPACE`、`build` と `run` の `-project` / `-workspace` の切り替え、`--copy`、`--setup`。冒頭のコメントの使い方にも 3 つを足す）
- [ ] **Step 3: 確かめる**（出力をそのまま報告に残す。work は `/private/tmp/claude-501/-Users-shinya-workspace-claude-LeafTimer/f5b6df2a-e732-4cdc-b1a8-41da23306c7c/scratchpad/dc-t1-<名前>`）
  - `bash -n device-check.sh` が通る
  - 失敗系 1: `--copy /nonexistent:app` → `ERROR:` と 0 以外、`build.log` が作られない
  - 失敗系 2: `--copy <実在のファイル>:no/such/dir` → 同上
  - 失敗系 3: `--setup "exit 3"` → `ERROR: setup failed`、0 以外、`build.log` が作られない
  - HMG の build（今の引数）: `bash device-check.sh build --repo /Users/shinya/workspace/claude/HiraganaMatchingGame --project <SKILL.md の例と同じ> --scheme <同> --app-bundle-id <HMG の ID> --work …/dc-t1-hmg` が `BUILD_RC=0`。引数は HMG の pbxproj と scheme を見て決め、報告に書く
  - 各確認の後に `cleanup` を実行し、`git -C <repo> worktree list` に残っていないこと
- [ ] **Step 4: SKILL.md を直す**（Workflow に LeafTimer の 1 行例、Status に「2 つ目のアプリ: LeafTimer（CocoaPods workspace）。Task 4 で結果を書く」）
- [ ] commit は無い（git 管理外）。報告に、バックアップとの `diff -u` を全部貼る

### Task 2: アプリに識別子を 5 つ足す

**Files:**
- Modify: `app/LeafTimer/View/TimerView.swift`、`app/LeafTimer/View/Settings/TimerSettingsSection.swift`、`app/LeafTimer/View/Settings/AboutSettingsSection.swift`、`app/LeafTimer/View/EnhancedSettingView.swift`
- Test: `app/LeafTimerTests/DeviceCheckIdentifierTests.swift`（`make add-file FILE=LeafTimerTests/DeviceCheckIdentifierTests.swift TARGET=test`）

**Interfaces:**
- Produces: Global Constraints の 5 つの識別子（Task 3 の UI テストが使う）

- [ ] **Step 1: 失敗するテストを書く**（ViewInspector。View の作り方は `TimerLeafLayerTests.swift` / `AutoStopNoticeTests.swift` に合わせ、TimerViewModel には Spy を渡す）
  - `testTimerViewHasSettingsButtonAndRemainingTimeIdentifiers`: TimerView で `find(viewWithAccessibilityIdentifier: "timer.settingsButton")` と `"timer.remainingTime"` が見つかる
  - `testSettingsHasWorkingTimePickerReviewAndDoneIdentifiers`: EnhancedSettingView（または各 Section）で `"settings.workingTimePicker"`、`"settings.reviewAppButton"`、`"settings.doneButton"` が見つかる。ViewInspector で toolbar の Button が見つからないときは、その 1 つだけ Section 単位で確かめ、見つけられなかった理由を報告に書く
- [ ] **Step 2: RED を見る**（`make unit-tests`。識別子が無いので throw）
- [ ] **Step 3: 識別子を足す**（既存の `accessibilityLabel` は変えない）
- [ ] **Step 4: `make tests`** — `Executed 286 + 足したテストの数`、0 failures、`** TEST SUCCEEDED **`
- [ ] **Step 5: mutation** — 識別子を 1 つずつ別の文字列にして、対応するテストが RED になる（5 つ）
- [ ] **Step 6: commit**（4 つの View・テスト・pbxproj をパス指定）`feat: 実機の UI テスト用に識別子を足す (#228)`

### Task 3: UI テストのターゲット・scheme・UI テスト 2 件

**Files:**
- Modify: `app/LeafTimer.xcodeproj/project.pbxproj`（xcodeproj gem の one-off で。スクリプトは scratchpad に置き、commit しない）
- Create: `app/LeafTimer.xcodeproj/xcshareddata/xcschemes/LeafTimerDeviceChecks.xcscheme`
- Create: `app/LeafTimerUITests/DeviceCheckUITests.swift`

**Interfaces:**
- Consumes: Task 2 の識別子
- Produces（Task 4 が使う）: scheme `LeafTimerDeviceChecks`、テスト `LeafTimerUITests/DeviceCheckUITests/testChangingWorkTimeWhileStoppedUpdatesRemaining`、`LeafTimerUITests/DeviceCheckUITests/testReviewButtonOpensAppStore`

- [ ] **Step 1: ターゲットと scheme を足す**（Global Constraints の値。`bundle exec ruby` で xcodeproj gem を使う。`leaftimer-xcode-deps` skill の target の節を読んでから）
- [ ] **Step 2: pbxproj の安定を確かめる** — `bundle exec pod install && make sort` を 2 回回して、2 回目で `git diff --stat` が変わらない。`make precheck` が通る（`pbxproj-structure-check` を含む）。`pod install` に警告が出ないこと
- [ ] **Step 3: UI テストを書く**（`DeviceCheckUITests: XCTestCase`、`continueAfterFailure = false`、各手順で `XCTAttachment(screenshot:)` を `.keepAlways` で残す）
  - `testChangingWorkTimeWhileStoppedUpdatesRemaining`（#223）: 起動 → `timer.remainingTime` のラベルが `25:00`（新しく入れた状態）→ `timer.settingsButton` → `settings.workingTimePicker` → メニューの `30分` → `settings.doneButton` → `timer.remainingTime` が `30:00`。最後に設定を 25 分に戻す手順は入れない（実機では最後にアプリごと消す）
  - `testReviewButtonOpensAppStore`（#216）: Simulator では `XCTSkip`（App Store が無い）。実機では `settings.reviewAppButton` を押し、`XCUIApplication(bundleIdentifier: "com.apple.AppStore").wait(for: .runningForeground, timeout: 15)` が true。false のときはスクショを残して fail（何が開いたかを Task 4 で見る）
- [ ] **Step 4: Simulator で回す** — `xcodebuild test -workspace LeafTimer.xcworkspace -scheme LeafTimerDeviceChecks -destination "platform=iOS Simulator,name=<専用に作った機種>"` で、#223 が pass、#216 が skipped。専用の Simulator を作って使い、終わったら消す。Simulator の新規インストールでは ATT ダイアログが出る — interruption monitor で閉じられることも、ここで確かめる
- [ ] **Step 5: `make tests`** — 件数が Task 2 の後と同じ（UI テストが入っていない）、0 failures
- [ ] **Step 6: mutation** — `30分` を選んだ後の期待値を `25:00` にして #223 が RED（Simulator）。戻す
- [ ] **Step 7: commit**（pbxproj・scheme・UI テスト）`feat: 実機確認用の UI テストのターゲットと scheme を足す (#228)`

### Task 4（コントローラ）: 実機で回し、#223・#216 に結果を書く

- [ ] **Step 1: build**（電話は要らない）: `bash device-check.sh build --repo /Users/shinya/workspace/claude/LeafTimer --ref HEAD --project app/LeafTimer.xcodeproj --workspace app/LeafTimer.xcworkspace --scheme LeafTimerDeviceChecks --app-bundle-id jp.ema.LeafTimer --setup "cd app && bundle exec pod install" --copy /Users/shinya/workspace/claude/LeafTimer/app/Keys.plist:app --copy /Users/shinya/workspace/claude/LeafTimer/app/GoogleService-Info.plist:app --work <scratchpad>/dc-228` → `BUILD_RC=0`。worktree の pbxproj で `jp.ema.LeafTimer.dev;` が 2 か所、`jp.ema.LeafTimerUITests;` が置き換わっていない
- [ ] **Step 2: `run --wait-unlock` を background で始めてから**、AskUserQuestion でロック解除を 1 回頼む（「初めてのアプリ」の説明: `.dev` のアプリと UI テストのランナーが入る、開発者アカウントに App ID が登録される、画面の端にときどき触れる、`.dev` は消さない）。`--device` は `xcodebuild -showdestinations` の id
- [ ] **Step 3: 結果を読む** — 2 件 pass、`UNINSTALLED` が出る。Firebase で起動直後に落ちたら、spec の手順（`BUNDLE_ID` を書き換えたコピーを `--copy`）で build からやり直す
- [ ] **Step 4: スクショを SendUserFile でオーナーへ**送り、#223・#216 に結果（合否・スクショの説明・「手元の Xcode 26.6 のビルドで確かめた」）をコメントして close。#228 にスクリプトの確認の出力（Task 1）と実機の結果をコメント
- [ ] **Step 5: 2 周目** — HMG の build（今の引数）をもう一度回す（Review Focus 1）。`cleanup` で worktree を消す
- [ ] **Step 6: SKILL.md の Status に LeafTimer の結果を書く**

### Task 5: archive へ移して PR を作る

- [ ] `git mv` で plan と spec を `archive/` へ → `make plan-docs-check` → commit `docs: #228 の plan と spec を archive へ移す`
- [ ] `git fetch && gh pr list --state all --head feat/issue-228-device-check` → push → `gh pr create`（本文は `Refs #228`。物差しは次のリリースで測るので close しない。グローバルスキルの変更は PR に入らないことと、バックアップの場所を書く）
- [ ] merge はしない（コントローラがルール 24 で行う）
