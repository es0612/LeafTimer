# #242 アラームを毎回最初から鳴らす・#246 評価依頼を出せた時だけ記録する Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** STOP の後のアラームが途中から鳴らないようにし (#242)、評価の依頼を出せなかった回を「依頼済み」と記録しない (#246)。1.6.5 に入れる。

**Architecture:** #242 は `DefaultAudioManager.finish()` / `finishBreak()` で `play()` の前に `stopAudioPlayer?.currentTime = 0` を入れる。#246 は `ReviewRequesting.requestReview()` を `-> Bool`（依頼できたか）にし、`TimerViewModel.requestReviewIfNeeded` は true のときだけ `lastReviewRequestedCount` を保存する。出せなかったしきい値は、`ThresholdReviewRequestPolicy` が `totalCount >= threshold` で判定しているので、次に前面で数えた回（6 回目など）で依頼される（ポリシーは変えない）。

**Tech Stack:** Swift / XCTest / Quick+Nimble（既存の `ReviewIntegrationSpec` に足すだけ。新規ファイルなし＝`make add-file` 不要）

**Spec:** issue #242・#246 の本文と、2026-12-05 トリアージでの PO の決定（#246 は案 (a) のみ。しきい値ちょうどでない回で依頼してよい）

## Global Constraints

- 新しい Swift ファイルを作らない（作るなら `make add-file`、ルール 28）
- ビルド/テストは `cd /Users/shinya/workspace/claude/LeafTimer/app &&` を前置し、`** TEST SUCCEEDED **` の存在と `** TEST FAILED **` の不在で判定（ルール 1）。Bash timeout は 600000
- `ThresholdReviewRequestPolicy`（`[5, 20, 50]`、`>=` 判定）は変えない
- `startAfterBreak()`（#240）は休憩の終わりのアラームを止めない。この挙動を変えない
- Edit 後は `git diff | cat -e` で触っていない空行のインデントが消えていないか確かめる

## Review Focus

1. **2 周目**: STOP → START → 作業の終わり を 2 回繰り返しても、2 回目のアラームも最初から鳴る → Task 1 のテストは 2 周回す
2. **休憩の終わり → 作業開始 (#240)**: `finishBreak()` に巻き戻しを足しても、`startAfterBreak()` の後アラームは鳴り続ける → 既存の `testStartAfterBreakKeepsBreakAlarmPlaying` が green のまま
3. **出せなかった後の次の回**: 5 回目で出せず、6 回目に前面で数えたら依頼され、6 が保存される → Task 2 のテスト B
4. **背面にいる間に 4→22 と数えた**: 前面に戻った後の最初の回で 1 回だけ依頼し、そのときの回数（例 23）を保存する。20 のしきい値も消化される（PO 決定の「ちょうどでなくてよい」の範囲。テストは足さない）
5. **設定画面の「このアプリを評価する」**: `openAppStoreReviewPage()` は変えない。`requestReview()` の戻り値を使わない呼び出し元は `@discardableResult` で警告を出さない

---

### Task 1: #242 アラームを毎回最初から鳴らす

**Files:**
- Modify: `app/LeafTimer/Components/DefaultAudioManager.swift`（`finish()` / `finishBreak()`）
- Test: `app/LeafTimerTests/AudioSystemVerificationTests.swift`（既存の `alarmPlayer(of:)` helper を使う。`testBreakAndWorkCompletionSymmetry` の `start() // Resume work` も直す）
- Modify: `docs/superpowers/specs/archive/2026-12-02-issue-240-break-end-alarm.md`（31 行目の後に追記）

- [ ] **Step 1: 失敗するテストを 2 件書く**（`// MARK: - 休憩の終わりのアラーム (#240)` の後ろの同じ class に足す）

```swift
// #242: AVAudioPlayer.stop() は currentTime を戻さない。STOP の後の次のアラームが途中から鳴らないこと
func testFinishRestartsAlarmFromBeginningAfterStop() {
    audioManager.setUp(workingSound: "rain1")
    for round in 1...2 {
        audioManager.finish()
        alarmPlayer(of: audioManager)?.currentTime = 2.0
        audioManager.stop()
        audioManager.finish()
        XCTAssertLessThan(alarmPlayer(of: audioManager)?.currentTime ?? 99, 1.0, "round \(round)")
        audioManager.stop()
    }
}

func testFinishBreakRestartsAlarmFromBeginningAfterStop() {
    // finish() と同じ形で finishBreak() を確かめる（2 周）
}
```

- [ ] **Step 2: RED を確かめる**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && xcodebuild -workspace LeafTimer.xcworkspace -scheme LeafTimer -destination "platform=iOS Simulator,name=iPhone 17,OS=latest" test -only-testing:LeafTimerTests/AudioSystemVerificationTests 2>&1 | grep -E "error:|Test Case .*(passed|failed)|\*\* TEST"`
Expected: 新しい 2 件が `XCTAssertLessThan failed: ("2.0…") is not less than ("1.0")` 系で FAIL（予測: 2.0 以上）。**予測と違う値（例: 0 で pass、nil で 99）なら止めて報告**（Simulator で `currentTime` が読めない可能性があるため）

- [ ] **Step 3: `finish()` と `finishBreak()` で `stopAudioPlayer?.play()` の直前に `stopAudioPlayer?.currentTime = 0` を入れる**（コメント 1 行: `// #242: stop() は再生位置を戻さないので、毎回最初から鳴らす`）

- [ ] **Step 4: `testBreakAndWorkCompletionSymmetry` の `audioManager.start() // Resume work` を `audioManager.startAfterBreak() // Resume work (#240 以降の流れ)` にする**

- [ ] **Step 5: GREEN を確かめる**（Step 2 と同じコマンド）。Expected: `AudioSystemVerificationTests` 全件 passed、`testStartAfterBreakKeepsBreakAlarmPlaying` を含む

- [ ] **Step 6: mutation** — `finish()` の巻き戻しだけを消す → `testFinishRestartsAlarmFromBeginningAfterStop` だけ FAIL。戻して `finishBreak()` 側を消す → `testFinishBreakRestartsAlarmFromBeginningAfterStop` だけ FAIL。戻す

- [ ] **Step 7: spec の追記** — 31 行目の直後に次の 1 段落を足す:
  `- 追記 (2026-12-05, #242): 「背面から戻ったとき」に start() が呼ばれるのはフェーズをまたいだときだけで、そのときアラームはもう鳴り終わっている。また stop() は再生位置を戻さないため、#242 で finish() / finishBreak() の play() の前に currentTime = 0 を入れた`

- [ ] **Step 8: Commit**

```bash
cd /Users/shinya/workspace/claude/LeafTimer && git add app/LeafTimer/Components/DefaultAudioManager.swift app/LeafTimerTests/AudioSystemVerificationTests.swift docs/superpowers/specs/archive/2026-12-02-issue-240-break-end-alarm.md && git commit -m "fix: STOP の後のアラームを毎回最初から鳴らす (#242)"
```

### Task 2: #246 評価依頼を出せた時だけ記録する

**Files:**
- Modify: `app/LeafTimer/Components/StoreKitReviewRequester.swift`（protocol と実装）
- Modify: `app/LeafTimer/ViewModel/TimerViewModel.swift:374-393`（`requestReviewIfNeeded`）
- Modify: `app/LeafTimerTests/MockReviewRequester.swift`
- Test: `app/LeafTimerTests/ReviewIntegrationSpec.swift`

**Interfaces:**
- Produces: `protocol ReviewRequesting { @MainActor @discardableResult func requestReview() -> Bool; func openAppStoreReviewPage() }`。true = `AppStore.requestReview(in:)` を呼べた（ダイアログが実際に出たかはシステムが決めるので分からない）、false = `.foregroundActive` の scene が無く何もしなかった
- `MockReviewRequester` に `var requestReviewResult = true` を足し、`requestReview()` は呼び出し回数を数えてからこれを返す

- [ ] **Step 1: 失敗するテストを 2 件、既存の `updates lastReviewRequestedCount after requesting a review` の後ろに書く**（同じ組み立て: `totalPomodoroCount` 4・`lastReviewRequestedCount` 0、`breakState = false` → `switchBreakState()`）

  - A: `it("does not update lastReviewRequestedCount when the review could not be requested")` — `mockReviewRequester.requestReviewResult = false`。4→5 の後、`requestReviewCallCount == 1` かつ保存値 `== 0`
  - B: `it("requests again on the next count after a review could not be requested (5 -> 6)")` — `requestReviewResult = false` で 4→5、`requestReviewResult = true` に変え、`breakState = false` → `switchBreakState()` で 5→6。`requestReviewCallCount == 2` かつ保存値 `== 6`

- [ ] **Step 2: Mock と protocol を変えてビルドを通す**（Step 3 の実装はまだ。`StoreKitReviewRequester.requestReview()` は guard で `false`、`AppStore.requestReview(in:)` の後で `true` を返す。`TimerViewModel` は戻り値を使わないまま）

- [ ] **Step 3: RED を確かめる**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && xcodebuild -workspace LeafTimer.xcworkspace -scheme LeafTimer -destination "platform=iOS Simulator,name=iPhone 17,OS=latest" test -only-testing:LeafTimerTests/ReviewIntegrationSpec 2>&1 | grep -E "error:|Test Case .*(passed|failed)|\*\* TEST"`
Expected: A は保存値 5（期待 0）で FAIL、B は呼び出し 1 回（期待 2）で FAIL。既存 4 件は pass。**違ったら止めて報告**

- [ ] **Step 4: `requestReviewIfNeeded` で、`MainActor.assumeIsolated { reviewRequester.requestReview() }` の戻り値を受け、false なら保存せずに return する**。コメント 1 行: `// #246: 前面で操作できる scene が無く依頼できなかった回は記録しない。次に前面で数えた回で依頼する`

- [ ] **Step 5: GREEN を確かめる**（Step 3 と同じコマンド）。Expected: `ReviewIntegrationSpec` 6 件 passed

- [ ] **Step 6: mutation** — Step 4 の `guard`/`if` を消す → A・B とも FAIL。戻す

- [ ] **Step 7: Commit**

```bash
cd /Users/shinya/workspace/claude/LeafTimer && git add app/LeafTimer/Components/StoreKitReviewRequester.swift app/LeafTimer/ViewModel/TimerViewModel.swift app/LeafTimerTests/MockReviewRequester.swift app/LeafTimerTests/ReviewIntegrationSpec.swift && git commit -m "fix: 評価の依頼を出せた時だけ依頼済みと記録する (#246)"
```

### Task 3: 全体の確認と PR

- [ ] **Step 1:** `cd /Users/shinya/workspace/claude/LeafTimer/app && make tests 2>&1 | tail -30`（timeout 600000）。Expected: `** TEST SUCCEEDED **` があり、`** TEST FAILED **` / `Error 6x` が無い。`Mach error -308` 系はルール 1 の手順で 1 回やり直す
- [ ] **Step 2:** `git diff origin/master | cat -e | grep -nE '^[-+][[:space:]]+\$$'` で空行のインデントだけの変更が無いことを確かめる
- [ ] **Step 3:** この plan を `git mv docs/superpowers/plans/2026-12-05-issue-242-246-alarm-rewind-review-record.md docs/superpowers/plans/archive/` して commit
- [ ] **Step 4:** push して PR を作る（base: master）。本文は `Closes #242` と `Closes #246`（どちらもユニットテストで受け入れを確かめられる）。#246 の「ダイアログが実際に出るか」は App Store 版でしか確かめられないので確かめていない、と書く。**merge はしない**（ルール 22）
