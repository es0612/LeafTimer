# #258 割り込みの後に作業の音を鳴らし直す Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 電話・Siri・アラームの割り込みが終わった後、またはアプリを開いた後に、作業中なら作業の音が戻る。

**Architecture:** `DefaultAudioManager` が「作業の音を鳴らしているはずか」を覚え、`interruptionNotification` の `.ended` + `shouldResume` で鳴らし直す。`TimerViewModel.handleWillEnterForeground` は、フェーズをまたいでいない復帰でも同じ入口 (`resumeWorkingSoundIfNeeded()`) を呼ぶ。

**Tech Stack:** Swift / AVFAudio (`AVAudioSession.interruptionNotification`) / XCTest

**Spec:** `docs/superpowers/specs/archive/2026-12-11-issue-258-audio-interruption-resume.md`

## Global Constraints

- 使う通知は従来の `AVAudioSession.interruptionNotification` だけ。iOS 27 の `resumptionRecommendationNotification` は使わない（手元と CI の Xcode 26.6 でコンパイルできない）
- `start()` / `startAfterBreak()` / `stop()` / `finish()` / `finishBreak()` の今の音の動きは変えない（フラグの更新だけ足す）
- `resumeWorkingSoundIfNeeded()` はアラーム (`stopAudioPlayer`) に触らない
- 新しい Swift ファイルは作らない（`make add-file` は不要）
- ビルド・テストは `cd /Users/shinya/workspace/claude/LeafTimer/app &&` を前置し、`** TEST SUCCEEDED **` の存在と `** TEST FAILED **` の不在で判定（CLAUDE.md ルール 1）
- 他リポの xcodebuild が `iPhone 17` を使っているので、専用の Simulator で回す: `SIMULATOR=leaftimer-258-iphone17`（iOS 27.2）。Simulator を kill しない
- 件数の基準: 直す前の master のテスト件数を B とする（Task 1 の Step 0 で実測して、この行の下に書き足す）。件数が「B + 足した件数」と違ったら止めて報告する
  - 実測 (2026-12-11): B = 309 件（2 件 skipped・失敗 0）。Task 1 の後 317 件、Task 2 の後 320 件
- PR 本文は `Refs #258`（`Closes` にしない。受け入れは実機の耳の確認で、merge の後になる）

## Review Focus

1. 割り込みが終わっても「再開してよい」が付かない → 自動では鳴らず、アプリを開くと鳴る → Task 1 テスト 2 / Task 2 テスト 1
2. STOP・作業の終わり・休憩中に割り込みが終わる → 作業の音は鳴らない → Task 1 テスト 4・5
3. 休憩明けのアラーム（約 6 秒）の間にアプリを開く → アラームは鳴り続ける → Task 1 テスト 6
4. 割り込みが 2 回続く／STOP して START し直した後の割り込み → 2 回目も戻る → Task 1 テスト 7
5. 音なし (`noSound`) の設定で割り込みが終わる → 落ちない → Task 1 テスト 8

---

### Task 1: `DefaultAudioManager` で割り込みの終わりを受ける

**Files:**
- Modify: `app/LeafTimer/Components/DefaultAudioManager.swift`
- Modify: `app/LeafTimerTests/SpyAudioManager.swift`
- Test: `app/LeafTimerTests/AudioSystemVerificationTests.swift`（末尾に extension を足す）

**Interfaces:**
- Produces:
  - `protocol AudioManager` に `func resumeWorkingSoundIfNeeded()` を足す
  - `DefaultAudioManager.init(notificationCenter: NotificationCenter = .default)`
  - `SpyAudioManager`: `resumeWorkingSoundIfNeeded()` は `calls.append("resumeWorkingSoundIfNeeded")` と `resumeWorkingSoundCallCount += 1`（`reset()` で 0 に戻す）

- [ ] **Step 0: 基準を取る**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && make unit-tests SIMULATOR=leaftimer-258-iphone17`
Expected: `** TEST SUCCEEDED **`。`Executed N tests, with 0 failures` の N を B として Global Constraints に書き足す

- [ ] **Step 1: 失敗するテストを書く**（`AudioSystemVerificationTests.swift` の末尾）

```swift
// MARK: - 割り込みの後に作業の音を鳴らし直す (#258)

extension AudioSystemVerificationTests {
    private func workingPlayer(of manager: DefaultAudioManager) -> AVAudioPlayer? {
        Mirror(reflecting: manager).children.first { $0.label == "workingAudioPlayer" }?.value as? AVAudioPlayer
    }

    /// 注入した NotificationCenter に、OS と同じ形の割り込みの通知を流す
    private func postInterruption(
        to center: NotificationCenter,
        type: AVAudioSession.InterruptionType,
        options: AVAudioSession.InterruptionOptions? = nil
    ) {
        var userInfo: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: type.rawValue]
        if let options { userInfo[AVAudioSessionInterruptionOptionKey] = options.rawValue }
        center.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: userInfo)
    }

    /// 作業の音を鳴らし、OS の割り込みに見立ててプレイヤーを pause した状態を作る
    private func makeInterruptedManager(sound: String = "rain1") -> (DefaultAudioManager, NotificationCenter) {
        let center = NotificationCenter()
        let manager = DefaultAudioManager(notificationCenter: center)
        manager.setUp(workingSound: sound)
        manager.start()
        workingPlayer(of: manager)?.pause()
        return (manager, center)
    }

    // 1
    func testInterruptionEndedWithShouldResumeRestartsWorkingSound() {
        let (manager, center) = makeInterruptedManager()
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false) // 前提: 割り込みで止まっている

        postInterruption(to: center, type: .ended, options: [.shouldResume])

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true)
    }

    // 2: 「再開してよい」が無ければ自動では鳴らさない。アプリを開いたとき (resumeWorkingSoundIfNeeded) に鳴る
    func testInterruptionEndedWithoutShouldResumeStaysSilentUntilResumeIsCalled() {
        let (manager, center) = makeInterruptedManager()

        postInterruption(to: center, type: .ended, options: [])
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false)

        manager.resumeWorkingSoundIfNeeded()
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true)
    }

    // 3
    func testInterruptionBeganDoesNotRestartWorkingSound() {
        let (manager, center) = makeInterruptedManager()

        postInterruption(to: center, type: .began)

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false)
    }

    // 4
    func testInterruptionEndedAfterStopDoesNotRestartWorkingSound() {
        let (manager, center) = makeInterruptedManager()
        manager.stop()

        postInterruption(to: center, type: .ended, options: [.shouldResume])
        manager.resumeWorkingSoundIfNeeded()

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false)
    }

    // 5: 作業の終わり (finish)・休憩に入った後 (finishBreak だけ) は鳴らさない
    func testInterruptionEndedAfterFinishDoesNotRestartWorkingSound() {
        for endPhase in ["finish", "finishBreak"] {
            let (manager, center) = makeInterruptedManager()
            if endPhase == "finish" { manager.finish() } else { manager.finishBreak() }

            postInterruption(to: center, type: .ended, options: [.shouldResume])
            manager.resumeWorkingSoundIfNeeded()

            XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false, endPhase)
        }
    }

    // 6: 休憩明けのアラームを止めずに、作業の音だけ鳴らし直す (#240 を壊さない)
    func testResumeAfterBreakKeepsBreakAlarmPlaying() {
        let manager = DefaultAudioManager(notificationCenter: NotificationCenter())
        manager.setUp(workingSound: "rain1")
        manager.finishBreak()
        manager.startAfterBreak()
        workingPlayer(of: manager)?.pause()

        manager.resumeWorkingSoundIfNeeded()

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true)
        XCTAssertEqual(alarmPlayer(of: manager)?.isPlaying, true)
    }

    // 7: 2 周目。割り込みが 2 回続いても、STOP → START の後でも戻る
    func testSecondInterruptionAndRestartedRunAlsoResume() {
        let (manager, center) = makeInterruptedManager()

        postInterruption(to: center, type: .ended, options: [.shouldResume])
        workingPlayer(of: manager)?.pause()
        postInterruption(to: center, type: .ended, options: [.shouldResume])
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true, "2 回目の割り込み")

        manager.stop()
        manager.start()
        workingPlayer(of: manager)?.pause()
        postInterruption(to: center, type: .ended, options: [.shouldResume])
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true, "STOP → START の後")
    }

    // 8
    func testInterruptionEndedWithNoSoundDoesNotCrash() {
        let (manager, center) = makeInterruptedManager(sound: "noSound")

        XCTAssertNoThrow(postInterruption(to: center, type: .ended, options: [.shouldResume]))
        XCTAssertNil(workingPlayer(of: manager))
    }
}
```

`alarmPlayer(of:)` は同じファイルの #240 の extension にある private の関数をそのまま使う。

- [ ] **Step 2: RED を見る**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && make unit-tests SIMULATOR=leaftimer-258-iphone17`
Expected: コンパイルエラー（`extra argument 'notificationCenter' in call` と `has no member 'resumeWorkingSoundIfNeeded'`）。`** TEST SUCCEEDED **` が出ない

- [ ] **Step 3: 実装する**

`DefaultAudioManager`:
- `init(notificationCenter: NotificationCenter = .default)`。`setupAudioSession()` の後に `interruptionNotification` を購読する（`object: audioSession`、`queue: nil`。通知はメインスレッドで届くので、その場で処理する）。token は保持し、`deinit` で外す
- `private var shouldPlayWorkingSound = false`。`start()` / `startAfterBreak()` で true、`stop()` / `finish()` / `finishBreak()` で false
- `func resumeWorkingSoundIfNeeded()`: `shouldPlayWorkingSound` が true のときだけ `activateAudioSessionIfNeeded()` → `workingAudioPlayer?.play()`
- 通知の処理: `AVAudioSessionInterruptionTypeKey` が `.ended` で、`AVAudioSessionInterruptionOptionKey` に `.shouldResume` が含まれるときだけ `resumeWorkingSoundIfNeeded()`。それ以外は何もしない

`SpyAudioManager`: Interfaces のとおり。

- [ ] **Step 4: GREEN を見る**

Run: Step 2 と同じ
Expected: `** TEST SUCCEEDED **`、`Executed (B + 8) tests, with 0 failures`

- [ ] **Step 5: mutation で RED を見る**（1 つずつ壊して戻す。コミットしない）

| 壊し方 | RED になるはずのテスト |
|---|---|
| `.shouldResume` の確認を外す | 2 |
| `.began` でも鳴らし直す | 3 |
| `resumeWorkingSoundIfNeeded()` のフラグの guard を外す | 4・5 |
| `stop()` でフラグを false にしない | 4 |
| `finish()` / `finishBreak()` でフラグを false にしない | 5 |
| `resumeWorkingSoundIfNeeded()` の中身を `start()` にする | 6 |
| 購読を外す | 1・7 |

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && xcodebuild -workspace LeafTimer.xcworkspace -scheme LeafTimer -destination "platform=iOS Simulator,name=leaftimer-258-iphone17,OS=latest" -only-testing:LeafTimerTests/AudioSystemVerificationTests test`
Expected: 表のテストが failed に出る。違ったら止めて報告する。最後に `git diff --stat` で mutation が残っていないことを確かめる

- [ ] **Step 6: Commit**

```bash
git add app/LeafTimer/Components/DefaultAudioManager.swift app/LeafTimerTests/SpyAudioManager.swift app/LeafTimerTests/AudioSystemVerificationTests.swift
git commit -m "fix: 割り込みが終わったら作業の音を鳴らし直す (#258)"
```

コミットの前に `git diff | cat -e` で、触っていない空行の行末スペースが消えていないかを見る。

---

### Task 2: アプリを開いたときにも鳴らし直す

**Files:**
- Modify: `app/LeafTimer/ViewModel/TimerViewModel.swift`（`handleWillEnterForeground` の `guard crossed else { … }` の中）
- Test: `app/LeafTimerTests/TimerNotificationIntegrationTests.swift`（末尾に extension を足す）

**Interfaces:**
- Consumes: Task 1 の `AudioManager.resumeWorkingSoundIfNeeded()` と `SpyAudioManager.calls` / `resumeWorkingSoundCallCount`

- [ ] **Step 1: 失敗するテストを書く**

```swift
// MARK: - 前面に戻ったときに作業の音を鳴らし直す (#258)

extension TimerNotificationIntegrationTests {
    // 1: 同じフェーズのまま戻る → 鳴らし直す入口だけを呼ぶ (start() はアラームを止めるので呼ばない)。2 回戻れば 2 回呼ぶ
    func testForegroundWithoutCrossingResumesWorkingSound() {
        let clock = FakeClock()
        let (vm, _, _, spyAudio) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        spyAudio.resetCalls()
        clock.advance(by: 60)
        vm.handleWillEnterForeground()
        XCTAssertEqual(spyAudio.calls, ["resumeWorkingSoundIfNeeded"])

        clock.advance(by: 60)
        vm.handleWillEnterForeground()
        XCTAssertEqual(spyAudio.calls, ["resumeWorkingSoundIfNeeded", "resumeWorkingSoundIfNeeded"])
    }

    // 2: 止まっているときは呼ばない
    func testForegroundWhileStoppedDoesNotResumeWorkingSound() {
        let clock = FakeClock()
        let (vm, _, _, spyAudio) = makeViewModel(clock: clock)

        clock.advance(by: 3600)
        vm.handleWillEnterForeground()

        XCTAssertEqual(spyAudio.resumeWorkingSoundCallCount, 0)
    }

    // 3: フェーズをまたいで戻ったときは、今までどおり stop / start の張り直しだけ
    func testForegroundAfterWorkEndDoesNotCallResume() {
        let clock = FakeClock()
        let (vm, _, _, spyAudio) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        spyAudio.resetCalls()
        clock.advance(by: TimeInterval(vm.fullTimeSecond + 10))
        vm.handleWillEnterForeground()

        XCTAssertEqual(spyAudio.calls, ["stop"])
    }
}
```

- [ ] **Step 2: RED を見る**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && xcodebuild -workspace LeafTimer.xcworkspace -scheme LeafTimer -destination "platform=iOS Simulator,name=leaftimer-258-iphone17,OS=latest" -only-testing:LeafTimerTests/TimerNotificationIntegrationTests test`
Expected: テスト 1 だけ failed（`[]` と `["resumeWorkingSoundIfNeeded"]` が等しくない）。テスト 2・3 は実装の前から通る「番人」なので、Step 5 の mutation で RED を見る

- [ ] **Step 3: 実装する**

`handleWillEnterForeground` の `guard crossed else {` の中、`currentTimeSecond = result.remainingSeconds` の後に `audioManager.resumeWorkingSoundIfNeeded()` を 1 行足す（コメントに #258 と「休憩中は AudioManager 側のフラグで鳴らない」を書く）。

- [ ] **Step 4: GREEN を見る**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && make unit-tests SIMULATOR=leaftimer-258-iphone17`
Expected: `** TEST SUCCEEDED **`、`Executed (B + 11) tests, with 0 failures`

- [ ] **Step 5: mutation で RED を見る**（1 つずつ壊して戻す。コミットしない）

| 壊し方 | RED になるはずのテスト |
|---|---|
| 足した 1 行を消す | 1 |
| 足した 1 行を `guard executeState, let endDate` の前へ動かす | 2 |
| 足した 1 行を `guard crossed else { … }` の前へ動かす | 3 |
| 足した 1 行を `audioManager.start()` に変える | 1 |

Run: Step 2 と同じ。Expected: 表のテストが failed に出る。違ったら止めて報告する

- [ ] **Step 6: Commit**

```bash
git add app/LeafTimer/ViewModel/TimerViewModel.swift app/LeafTimerTests/TimerNotificationIntegrationTests.swift
git commit -m "fix: 前面に戻ったときにも作業の音を鳴らし直す (#258)"
```

---

### Task 3: 全体のテストと PR

**Files:**
- Move: この plan と spec を `archive/` へ（`git mv`）

- [ ] **Step 1: `make tests` を通す**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && make tests SIMULATOR=leaftimer-258-iphone17`
Expected: `** TEST SUCCEEDED **` があり、`** TEST FAILED **` / `Error 6` / `No rule to make target` が無い。SwiftLint の新しい警告が無い

- [ ] **Step 2: plan と spec を archive へ移してコミットする**

```bash
git mv docs/superpowers/plans/2026-12-11-issue-258-audio-interruption-resume.md docs/superpowers/plans/archive/
git mv docs/superpowers/specs/2026-12-11-issue-258-audio-interruption-resume.md docs/superpowers/specs/archive/
git commit -m "docs: #258 の計画と設計を archive へ移す"
```

- [ ] **Step 3: PR を作る**

`git fetch && gh pr list --state all --head fix/issue-258-audio-interruption-resume` で既存の PR が無いことを確かめてから push し、`gh pr create`。本文は `Refs #258`、テストの件数（B → B + 11）、mutation の結果、未確認（実機の耳の確認は 1.6.5 の提出前のチェック表で行う）を書く。merge はこの plan に含めない。
