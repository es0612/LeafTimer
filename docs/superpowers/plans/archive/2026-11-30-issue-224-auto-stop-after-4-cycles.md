# #224 止め忘れたタイマーを 4 往復で止める Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** スタートを押してから作業が 4 回終わったら、その後の休憩の終わりでタイマーを止め、止め忘れで回数が増え続けないようにする。

**Architecture:** 上限の値 `AutoStopPolicy.workLimit = 4` を 1 か所に置き、`PhaseReconciler`（戻ったときの一括）・`NotificationChainBuilder`（通知の予約）・`TimerViewModel.updateTime`（前面と背面）の 3 か所が同じ規則で止まる。一括で数える回は、各回が終わった時刻の日付で記録する。

**Tech Stack:** Swift / SwiftUI、XCTest、ViewInspector（View の構造）

**Spec:** `docs/superpowers/specs/2026-11-30-issue-224-auto-stop-after-4-cycles.md`

## Global Constraints

- 上限は 4（作業 4 回の後の休憩が終わったら止める。5 回目の作業は始めない）。値は `AutoStopPolicy.workLimit` だけに置く
- 回数はスタートを押すたびに 0 に戻す。手動の reset（左上のボタン）では戻さない
- 止まった後の状態: `executeState = false`、`endDate = nil`、`timerManager.stop()`、`notificationScheduler.cancelAll()`、`isIdleTimerDisabled = false`、`breakState = false`、`currentTimeSecond = fullTimeSecond`
- 止まる時点の音とバイブは、今の休憩の終わりと同じ（バイブは `vibration` が ON のときだけ、音は `audioManager.finishBreak()`）。**自動停止では `audioManager.stop()` を呼ばない**: `DefaultAudioManager.stop()` は終わりの音（`stopAudioPlayer`）も止めるので、呼ぶと鳴った直後に切れる。作業の音は `finishBreak()` が止める
- 基準（2026-11-30、`7acba52` での `make tests`）: `Executed 257 tests, with 2 tests skipped and 0 failures`、`** TEST SUCCEEDED **`。各 Task の後は 257 + その Task までに足したテストの数になり、failed 0 のまま。件数が減ったら止めて報告
- 文言（固定。ja / en の `app/LeafTimer/App/{ja,en}.lproj/Localizable.strings` に足す）:
  - `notification.autoStop.title` = ja「タイマーを止めました」/ en「Timer stopped」
  - `notification.autoStop.body` = ja「4 回続けたので止めました。続けるときはスタートを押してください」/ en「Stopped after 4 Pomodoros in a row. Tap Start to keep going.」
  - `timer.autoStop.message` = ja「4 回続けたのでタイマーを止めました」/ en「Stopped after 4 Pomodoros in a row」
- 新しいテストは XCTest。Quick/Nimble は新しく足さない（ルール 43）。Swift ファイルの追加は `make add-file`（ルール 28）
- ビルドとテストは `cd /Users/shinya/workspace/claude/LeafTimer/app && make tests`。成否は `** TEST SUCCEEDED **` があり `** TEST FAILED **` が無いことで見る（ルール 1）。subagent は Bash の timeout を 600000 にする

## Review Focus

1. **古い版の予約が残った端末**: 更新前に予約された ID `0`〜`5` と、新しい最大 9 件（ID `0`〜`8`）の両方を `cancelAll()` が消すこと → Task 2 のテスト `testCancelIdentifiersCoverLongestChain`（`cancelAll()` が実際に使う ID の一覧を検証する）
6. **連続日数**: 一括で前日と今日の回を記録したとき、前日と今日の回数が分かれ、連続が 1 増えること（spy ではなく `LocalSessionStatsRepository` で）→ Task 3 `testRecordingYesterdayThenTodayExtendsStreak`
2. **休憩の途中でスタートした場合**: 「作業 4 回の後の休憩の終わり」で止まり、最初の休憩の終わりでは止まらないこと → Task 1 `testStartedInBreakStopsAfterFourthWorksBreak`、Task 2 `testChainFromBreakHasNineEntries`
3. **前面で 2 回数えてから背面に回り、戻った場合**: 前面で数えた回数を引き継ぎ、残り 2 回で止まること → Task 3 `testForegroundCountCarriesIntoReconcile`
4. **0 時をまたいで戻った場合**: 前日に終わった回は前日、今日に終わった回は今日で記録すること → Task 1 `testWorkEndDatesAreActualEndTimes`、Task 3 `testReconcileRecordsEachWorkOnItsOwnDate`
5. **バイブを OFF にしている人**: 自動で止まったときに、タップの手応え（`sensoryFeedback`）も鳴らないこと。手応えの trigger を `executeState` からタップの回数に変える → Task 4（ViewInspector で手応えを読めないため、コードの確認と Simulator で見る）

---

### Task 1: PhaseReconciler に上限と各回の日付を持たせる

**Files:**
- Modify: `app/LeafTimer/Components/PhaseReconciler.swift`
- Test: `app/LeafTimerTests/PhaseReconcilerTests.swift`

**Interfaces:**
- Produces:
  - `enum AutoStopPolicy { static let workLimit = 4 }`（`PhaseReconciler.swift` に置く）
  - `struct PhaseReconcileResult: Equatable { let breakState: Bool; let completedWorkEndDates: [Date]; let remainingSeconds: Int; let newEndDate: Date; let stopped: Bool; var completedWorkCount: Int { completedWorkEndDates.count } }`
  - `PhaseReconciler.reconcile(endDate: Date, breakState: Bool, workDuration: Int, breakDuration: Int, now: Date, completedWorkSoFar: Int = 0) -> PhaseReconcileResult`
- 規則: ループの中で、作業の終わりをまたいだら終わった時刻（その時点の `end`）を配列に足す。休憩の終わりをまたいだとき、`completedWorkSoFar + 配列の数 >= AutoStopPolicy.workLimit` なら `stopped = true` で止める。止まったときは `breakState = false`、`remainingSeconds = workDuration`、`newEndDate = その休憩の終わり`

- [ ] **Step 1: 失敗するテストを書く**（既存の `testNoCrossingUpdatesRemainingOnly` の期待値は、新しい memberwise init（`completedWorkEndDates: []`, `stopped: false`）に書き換える）
  - `testStopsAtBreakEndAfterFourthWork`: `breakState: false`、作業 25 分・休憩 5 分、`now = endDate + 4 * (work + brk) - work + 3600`（4 回目の休憩の終わりより 1 時間後）→ `stopped == true`、`completedWorkCount == 4`、`breakState == false`、`remainingSeconds == work`、`newEndDate == 4 回目の休憩の終わり`
  - `testDoesNotStopBeforeLimit`: 3 往復だけまたぐ → `stopped == false`、`completedWorkCount == 3`
  - `testStartedInBreakStopsAfterFourthWorksBreak`: `breakState: true` から 10 時間後 → `completedWorkCount == 4`、`stopped == true`（最初の休憩の終わりでは止まらない）
  - `testCompletedWorkSoFarShortensTheRun`: `completedWorkSoFar: 2` で 10 時間後 → `completedWorkCount == 2`、`stopped == true`
  - `testWorkEndDatesAreActualEndTimes`: `completedWorkEndDates == [endDate, endDate + brk + work, …]`（各回の終わりの時刻と一致）

- [ ] **Step 2: テストが失敗することを確かめる**
  Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && make unit-tests`
  Expected: コンパイルエラー（`completedWorkEndDates` / `stopped` / `completedWorkSoFar` が無い）

- [ ] **Step 3: 上の Interfaces のとおりに `AutoStopPolicy` と `reconcile` を直す。`TimerViewModel.handleWillEnterForeground` は `completedWorkCount` をそのまま使えるので、この Task ではまだ触らない**

- [ ] **Step 4: テストが通ることを確かめる**
  Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && make tests`
  Expected: `** TEST SUCCEEDED **`、failed 0

- [ ] **Step 5: mutation を見る**（ルール 8）: ① 上限の比較を `>` にする → `testStopsAtBreakEndAfterFourthWork` が RED ② 休憩の終わりではなく作業の終わりで止める → `testStartedInBreakStopsAfterFourthWorksBreak` か `testStopsAtBreakEndAfterFourthWork` が RED ③ `completedWorkSoFar` を足さない → `testCompletedWorkSoFarShortensTheRun` が RED ④ 日付に `now` を入れる → `testWorkEndDatesAreActualEndTimes` が RED。各 mutation を戻してから次へ

- [ ] **Step 6: Commit**
  `git add app/LeafTimer/Components/PhaseReconciler.swift app/LeafTimerTests/PhaseReconcilerTests.swift && git commit -m "feat: 戻ったときの一括で、作業 4 回の後の休憩の終わりで止める (#224)"`

### Task 2: 通知の予約を止まる時点までにし、最後の文を変える

**Files:**
- Modify: `app/LeafTimer/Components/NotificationScheduler.swift`（`NotificationChainBuilder`）
- Modify: `app/LeafTimer/Components/DefaultNotificationScheduler.swift:63`（`cancelAll` の ID の範囲）
- Modify: `app/LeafTimer/App/ja.lproj/Localizable.strings`、`app/LeafTimer/App/en.lproj/Localizable.strings`（Global Constraints の 3 キー）
- Test: `app/LeafTimerTests/NotificationChainBuilderTests.swift`、`app/LeafTimerTests/TimerNotificationIntegrationTests.swift`（件数 6 の期待値を直す）

**Interfaces:**
- Consumes: `AutoStopPolicy.workLimit`（Task 1）
- Produces:
  - `NotificationChainBuilder.build(endDate: Date, breakState: Bool, workDuration: Int, breakDuration: Int, completedWorkSoFar: Int = 0) -> [NotificationEntry]`
  - `NotificationChainBuilder.maxEntries: Int`（= `AutoStopPolicy.workLimit * 2 + 1`。休憩の途中から始めたときの最長）
  - `DefaultNotificationScheduler.allIdentifiers: [String]`（static。`(0..<NotificationChainBuilder.maxEntries).map { identifierPrefix + String($0) }`）。`cancelAll()` はこの一覧だけを使う
  - `static let cycles` は消す（参照は `DefaultNotificationScheduler.cancelAll` だけ。`maxEntries` に置き換える）
- 規則: フェーズを順にたどり、作業の終わりで回数を 1 足す。休憩の終わりで `completedWorkSoFar + 回数 >= workLimit` なら、その 1 件を `notification.autoStop.title` / `.body` にして終える

- [ ] **Step 1: 失敗するテストを書く**
  - `testChainFromWorkStopsAfterFourthBreak`: 作業中・0 回から → 8 件。`entries[7].titleKey == "notification.autoStop.title"`、`bodyKey == "notification.autoStop.body"`、`fireDate == endDate + 4 * brk + 3 * work`
  - `testChainFromBreakHasNineEntries`: 休憩中・0 回から → 9 件。最後が autoStop
  - `testChainShrinksWithCompletedWorkSoFar`: 作業中・`completedWorkSoFar: 2` → 4 件（作業・休憩・作業・休憩(autoStop)）
  - `testCancelIdentifiersCoverLongestChain`: `NotificationChainBuilder.maxEntries == 9`、かつ `DefaultNotificationScheduler.allIdentifiers` が ID `0`〜`8` の 9 件（古い版の `0`〜`5` を含む）
  - `testAutoStopKeysExistInBothLanguages`: 3 キーが ja / en の両方で `"<<missing>>"` ではない（`LocalizationTestSupport` の `localized(_:locale:)` を使う）
  - 既存の件数 6 の期待値は 3 か所（grep `count, 6)` で確認済み）: `NotificationChainBuilderTests.swift:16`、`TimerNotificationIntegrationTests.swift:39`、`TimerNotificationIntegrationTests.swift:253`。どれも作業中・0 回からの予約なので 8 に直す。ほかに件数を前提にした箇所が見つかったら止めて報告

- [ ] **Step 2: テストが失敗することを確かめる**（`make unit-tests`。件数と autoStop のキーで落ちる）

- [ ] **Step 3: Interfaces のとおりに `build` と `maxEntries` を実装し、`cancelAll` の ID を `0..<NotificationChainBuilder.maxEntries` にする。3 キーを両方の `Localizable.strings` の `notification.breakEnd.body` の次に足す**

- [ ] **Step 4: `make tests` で `** TEST SUCCEEDED **`、failed 0**

- [ ] **Step 5: mutation**: ① autoStop にせず breakEnd のままにする → `testChainFromWorkStopsAfterFourthBreak` が RED ② `maxEntries` を `workLimit * 2` にする → `testCancelIdentifiersCoverLongestChain` が RED ③ `completedWorkSoFar` を無視する → `testChainShrinksWithCompletedWorkSoFar` が RED ④ en の 1 キーを消す → `testAutoStopKeysExistInBothLanguages` が RED

- [ ] **Step 6: Commit**（`NotificationScheduler.swift`・`DefaultNotificationScheduler.swift`・2 つの `Localizable.strings`・2 つのテストファイルをパス指定で add）
  `git commit -m "feat: 通知の予約を止まる時点までにし、最後の通知で止めたことを知らせる (#224)"`

### Task 3: TimerViewModel で数え、4 往復で止める

**Files:**
- Modify: `app/LeafTimer/ViewModel/TimerViewModel.swift`
- Test: `app/LeafTimerTests/TimerNotificationIntegrationTests.swift`

**Interfaces:**
- Consumes: `AutoStopPolicy.workLimit`、`PhaseReconciler.reconcile(…, completedWorkSoFar:)`、`PhaseReconcileResult.completedWorkEndDates` / `.stopped`（Task 1）、`NotificationChainBuilder.build(…, completedWorkSoFar:)`（Task 2）
- Produces:
  - `private(set) var completedWorkInRun: Int`（スタートで 0。`countWork` のたびに +1）
  - `@Published private(set) var autoStopped: Bool`（自動で止まったら true。スタートで false）
  - `func countWork(at date: Date)`（`recordSession(today: DateManager.convertTimeToString(time: date))`。その後の `todaysCount` は `DateManager.convertTimeToString(time: now())` のキーで読む。引数なしの `countWork()` は `countWork(at: now())` を呼ぶ形で残す）
- 規則:
  - `updateTime` で残り 0 のとき、`breakState == true` かつ `completedWorkInRun >= AutoStopPolicy.workLimit` なら、バイブ（ON のとき）→ `audioManager.finishBreak()` → 自動停止（Global Constraints の状態。`audioManager.stop()` は呼ばない）→ `autoStopped = true`。それ以外は今までどおり
  - 手で止める処理と自動停止で共通の部分（タイマー・通知・画面ロック・状態）は private の 1 関数にまとめ、音の扱いだけを呼び出し側に残す
  - `handleWillEnterForeground` は `completedWorkSoFar: completedWorkInRun` を渡し、`completedWorkEndDates` の各日付で `countWork(at:)` を呼ぶ。`stopped` なら自動停止（音・バイブは鳴らさない。背面で最後の通知が届いているため）→ `autoStopped = true`
  - `rescheduleNotifications` は `completedWorkSoFar: completedWorkInRun` を渡す

- [ ] **Step 1: 失敗するテストを書く**（`makeViewModel(clock:)` を使う。前面のフェーズ切り替えは、既存の `testNaturalPhaseSwitchReschedulesChain` と同じく `vm.currentTimeSecond = 0; vm.updateTime()` で進める）
  - `testForegroundStopsAfterFourCycles`: スタート → 切り替えを 8 回 → `executeState == false`、`autoStopped == true`、`breakState == false`、`currentTimeSecond == fullTimeSecond`、`spyStats.recordSessionCallCount == 4`、`spyAudio.finishBreakCallCount` が 1 増えた、`spyAudio.stopCallCount` は増えていない、作業の音の開始（`startCallCount`）は増えていない、`spyNotification.cancelAllCallCount` が 1 増えた（`SpyAudioManager` のプロパティ名は実物に合わせる）
  - `testReconcileStopStartsNoAudioAndNoChain`: 10 時間後に戻って止まったとき、作業の音を始めず、新しい予約（`scheduledChains` の件数）も増えない
  - `testForegroundDoesNotStopBeforeLimit`: 切り替え 7 回 → `executeState == true`、`autoStopped == false`
  - `testRestartAfterAutoStopRunsFourMoreCycles`（2 周目）: 上の 8 回で止まった後にスタート → `autoStopped == false`、`completedWorkInRun == 0`。さらに 8 回で再び止まり、`recordSessionCallCount == 8`
  - `testManualResetKeepsRunCount`: 2 回数えた後に `vm.reset()` → `completedWorkInRun == 2`
  - `testForegroundCountCarriesIntoReconcile`: 前面で 2 回数えて休憩中 → `clock.advance(by: 10 時間)` → `handleWillEnterForeground()` → `recordSessionCallCount == 4`、`executeState == false`、`autoStopped == true`
  - `testReconcileRecordsEachWorkOnItsOwnDate`: `SpySessionStatsRepository` に `recordedTodays: [String]` を足す。0 時の 10 分前に作業が終わるように `FakeClock(start:)` を置き、またいで戻る → 記録の 1 件目が前日、2 件目以降が当日のキー（`DateManager.convertTimeToString(time:)` で期待値を作る）
  - `testRecordingYesterdayThenTodayExtendsStreak`（`SessionStatsLogicTests.swift` に足す。spy ではなく `LocalSessionStatsRepository` と `MockUserDefaultWrapper`）: 前日のキー → 今日のキーの順に `recordSession` → `dailyCount` が前日 1・今日 1 に分かれ、`currentStreak == 2`
  - `testRescheduleAfterTwoWorksSchedulesRemainingOnly`: 前面で 2 回数えた後（休憩中）の予約（`spyNotification.scheduledChains.last`）が 5 件（休憩・作業・休憩・作業・休憩）で、最後が autoStop

- [ ] **Step 2: テストが失敗することを確かめる**（`make unit-tests`。`autoStopped` / `completedWorkInRun` が無いことのコンパイルエラー）

- [ ] **Step 3: Interfaces の規則どおりに実装する。自動停止は、手で止める処理と同じものを private の 1 関数にまとめて両方から呼ぶ**

- [ ] **Step 4: `make tests` で `** TEST SUCCEEDED **`、failed 0**（`TimerCoreLogicSpec` の `lastRecordedToday == DateManager.getToday()` は、既定の `now`（`Date()`）なので変わらない想定。落ちたら止めて報告）

- [ ] **Step 5: mutation**: ① 上限の判定を外す → `testForegroundStopsAfterFourCycles` が RED ② スタートで 0 に戻さない → `testRestartAfterAutoStopRunsFourMoreCycles` が RED ③ `reset()` で 0 に戻す → `testManualResetKeepsRunCount` が RED ④ reconcile に `completedWorkSoFar` を渡さない → `testForegroundCountCarriesIntoReconcile` が RED ⑤ `countWork(at:)` の日付に `now()` を使う → `testReconcileRecordsEachWorkOnItsOwnDate` が RED ⑥ 予約に `completedWorkSoFar` を渡さない → `testRescheduleAfterTwoWorksSchedulesRemainingOnly` が RED

- [ ] **Step 6: Commit**（`TimerViewModel.swift`・`TimerNotificationIntegrationTests.swift`・`SpySessionStatsRepository.swift`・`SessionStatsLogicTests.swift`）
  `git commit -m "feat: 作業 4 回の後の休憩の終わりでタイマーを止め、各回を終わった日で数える (#224)"`

### Task 4: タイマー画面に 1 行出し、タップの手応えをタップだけにする

**Files:**
- Modify: `app/LeafTimer/View/TimerView.swift`（`StatChip` の並びの直前に 1 行。`sensoryFeedback` の trigger）
- Create: `app/LeafTimerTests/AutoStopNoticeTests.swift`（`make add-file FILE=LeafTimerTests/AutoStopNoticeTests.swift TARGET=test`）

**Interfaces:**
- Consumes: `TimerViewModel.autoStopped`（Task 3）
- Produces: `autoStopped == true` のときだけ、`Text(NSLocalizedString("timer.autoStop.message", …))` を `.accessibilityIdentifier("timer.autoStopNotice")` 付きで出す。見た目は `.font(.footnote)`、`.foregroundStyle(.secondary)`、複数行を許す
- 手応え: `@State private var timerButtonTapCount = 0` を足し、`didTapTimerButton` で +1、`.sensoryFeedback(.impact(weight: .medium), trigger: timerButtonTapCount)` にする。既存のコメント「executeState はタップ以外で変化しない」は、自動停止で変わるようになったことに書き換える

- [ ] **Step 1: 失敗するテストを書く**（`TimerLeafLayerTests` と同じ作り方で TimerView を作る）
  - `testNoticeHiddenWhileNotAutoStopped`: `find(viewWithAccessibilityIdentifier: "timer.autoStopNotice")` が throw する
  - `testNoticeShownAfterAutoStop`: ViewModel を Task 3 の手順（スタート → 切り替え 8 回）で自動停止させてから View を作る → 見つかり、文字列が `timer.autoStop.message` の訳と一致

- [ ] **Step 2: 失敗を確かめる → Step 3: 実装 → Step 4: `make tests` で `** TEST SUCCEEDED **`、failed 0**

- [ ] **Step 5: mutation**: 表示の条件を外す → `testNoticeHiddenWhileNotAutoStopped` が RED

- [ ] **Step 6: Simulator で 1 回見る**（skill `leaftimer-simulator-verification`）: 設定を作業 5 分・休憩 1 分にし、前面のまま 4 往復（24 分）流す。止まって 1 行が出ること、START を押すと 1 行が消えることをスクショで残す。light / dark の 2 枚（ルール 31。背景は止まった後の work 状態）。あわせて、もう 1 台の Simulator（iPhone SE、文字サイズ最大の AX5）で同じ 24 分を並行に流し、1 行が増えても START ボタンと「今日 N」が画面に収まるかを見る（#191 で SE × AX4〜5 は余白が少ない）。収まらなければ止めて報告

- [ ] **Step 7: Commit**（`TimerView.swift`・`AutoStopNoticeTests.swift`・`project.pbxproj`）
  `git commit -m "feat: 自動で止めたことをタイマー画面に 1 行で出す (#224)"`

### Task 5: archive へ移して PR を作る

- [ ] **Step 1**: `git mv docs/superpowers/plans/2026-11-30-issue-224-auto-stop-after-4-cycles.md docs/superpowers/plans/archive/` と、spec も同じく `docs/superpowers/specs/archive/` へ。`make tests` の `plan-docs-check` が通ること
- [ ] **Step 2**: Commit `docs: #224 の plan と spec を archive へ移す`
- [ ] **Step 3**: `git fetch && gh pr list --state all --head fix/issue-224-auto-stop`（ルール 21）→ push → `gh pr create`。本文は `Refs #224`（背面の音で動き続ける経路は実機で確かめるまで未確認のため `Closes` にしない）。止まるまでの時間の表（spec）と、Simulator のスクショはユーザーが PR に添付する旨（ルール 25）を書く
- [ ] **merge はしない**（ルール 22。レビュー後にコントローラが行う）
