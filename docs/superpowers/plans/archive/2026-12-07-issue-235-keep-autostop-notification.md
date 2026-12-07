# #235 自動停止の通知を残す Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 自動停止の後にアプリを開いても、届いた「止めました」の通知を通知センターに残す。

**Architecture:** 「止めました」の通知だけ ID を `jp.ema.LeafTimer.autoStop` に分ける。`cancelAll()`（止める処理）は届いた autoStop を消さず、`scheduleChain`（稼働中だけ呼ばれる）は前の回の autoStop も消す。ID の一覧は `DefaultNotificationScheduler` の static な純粋関数にしてテストする。

**Tech Stack:** Swift / UserNotifications / XCTest

**Spec:** `docs/superpowers/specs/archive/2026-12-07-issue-235-keep-autostop-notification.md`

## Global Constraints

- 新しい ID は `jp.ema.LeafTimer.autoStop`。ほかの ID（`jp.ema.LeafTimer.phase.<0..8>`）と `allIdentifiers` は変えない（古い版の予約を消すため）
- `TimerViewModel` の呼び出し（`cancelAll` / `scheduleChain`）は変えない
- ビルド・テストは `cd /Users/shinya/workspace/claude/LeafTimer/app &&` を前置し、`** TEST SUCCEEDED **` の存在と `** TEST FAILED **` の不在で判定（CLAUDE.md ルール 1）
- 並行の xcodebuild（他リポ）が居るので、Simulator を kill しない

## Review Focus

1. 自動停止 → アプリを開く（`willEnterForeground` → `autoStop()` → `cancelAll()`）で、届いた autoStop が残る → Task 1 のテスト 3 と Task 2 の Simulator
2. 次の START（`scheduleChain`）で、前の回の autoStop が通知センターから消える → Task 1 のテスト 4
3. 手動 STOP で、まだ届いていない autoStop の予約が消える（止めたのに 24 分後に「止めました」が来ない）→ Task 1 のテスト 2
4. 休憩の途中から始めた最長のチェーン（9 件）でも、autoStop は 1 件だけ専用 ID になる → Task 1 のテスト 1（index 8）
5. コールドスタート（init の `cancelAll()`）でも届いた autoStop は残る → テスト 3 と同じ関数を通るので追加テストなし

---

### Task 1: ID の分け方と、消す ID の一覧

**Files:**
- Modify: `app/LeafTimer/Components/DefaultNotificationScheduler.swift`
- Test: `app/LeafTimerTests/NotificationChainBuilderTests.swift`（既存のファイルに足す。`make add-file` は不要）

**Interfaces:**
- Produces（すべて `DefaultNotificationScheduler` の static）:
  - `static let autoStopIdentifier = "jp.ema.LeafTimer.autoStop"`
  - `static func identifier(for entry: NotificationEntry, at index: Int) -> String` — `entry.titleKey == "notification.autoStop.title"` なら `autoStopIdentifier`、それ以外は今と同じ `identifierPrefix + String(index)`
  - `static var pendingIdentifiersToCancel: [String]` — `allIdentifiers + [autoStopIdentifier]`
  - `static func deliveredIdentifiersToRemove(includingAutoStop: Bool) -> [String]` — `false` なら `allIdentifiers`、`true` なら `allIdentifiers + [autoStopIdentifier]`

- [ ] **Step 1: 失敗するテストを 4 件書く**

```swift
// Issue #235: 「止めました」の通知だけ ID を分け、止める処理では届いたものを消さない
func testAutoStopEntryUsesItsOwnIdentifier() {
    let date = Date(timeIntervalSince1970: 0)
    let autoStop = NotificationEntry(fireDate: date, titleKey: "notification.autoStop.title", bodyKey: "notification.autoStop.body")
    let workEnd = NotificationEntry(fireDate: date, titleKey: "notification.workEnd.title", bodyKey: "notification.workEnd.body")
    XCTAssertEqual(DefaultNotificationScheduler.identifier(for: autoStop, at: 8), "jp.ema.LeafTimer.autoStop")
    XCTAssertEqual(DefaultNotificationScheduler.identifier(for: workEnd, at: 0), "jp.ema.LeafTimer.phase.0")
}

func testPendingCancelIncludesAutoStop() {
    XCTAssertEqual(DefaultNotificationScheduler.pendingIdentifiersToCancel,
                   DefaultNotificationScheduler.allIdentifiers + ["jp.ema.LeafTimer.autoStop"])
}

func testStoppingKeepsDeliveredAutoStop() {
    let ids = DefaultNotificationScheduler.deliveredIdentifiersToRemove(includingAutoStop: false)
    XCTAssertEqual(ids, DefaultNotificationScheduler.allIdentifiers)
    XCTAssertFalse(ids.contains("jp.ema.LeafTimer.autoStop"))
}

func testNextStartRemovesDeliveredAutoStop() {
    XCTAssertTrue(DefaultNotificationScheduler.deliveredIdentifiersToRemove(includingAutoStop: true)
        .contains("jp.ema.LeafTimer.autoStop"))
}
```

- [ ] **Step 2: 失敗を確かめる**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && xcodebuild -workspace LeafTimer.xcworkspace -scheme LeafTimer -destination "platform=iOS Simulator,name=iPhone 17,OS=latest" -only-testing:LeafTimerTests/NotificationChainBuilderTests test`
Expected: ビルドエラー（`autoStopIdentifier` などが無い）

- [ ] **Step 3: 実装する**

- 上の 4 つを足す
- `addRequests` の `identifier:` を `Self.identifier(for: entry, at: index)` にする
- 消す処理を `private func removeAll(includingDeliveredAutoStop: Bool)` にまとめる: `lastEntries = []`、`removePendingNotificationRequests(withIdentifiers: Self.pendingIdentifiersToCancel)`、`removeDeliveredNotifications(withIdentifiers: Self.deliveredIdentifiersToRemove(includingAutoStop: includingDeliveredAutoStop))`
- `cancelAll()` は `removeAll(includingDeliveredAutoStop: false)`、`scheduleChain` の先頭は `removeAll(includingDeliveredAutoStop: true)`
- `cancelAll` のコメント（#120 M-1 の「scheduleChain 経由でも呼ばれる」）を今の動きに合わせて直し、#235 の理由を 1 行足す

- [ ] **Step 4: 通ることを確かめる**

同じコマンド。Expected: `** TEST SUCCEEDED **`、NotificationChainBuilderTests は 8 + 4 = 12 件 passed

- [ ] **Step 5: mutation で番人を確かめる（ルール 8）**

1 つずつ入れて同じコマンド → RED を見て戻す:
- M1: `identifier(for:at:)` を常に `identifierPrefix + String(index)` に → テスト 1 が RED
- M2: `pendingIdentifiersToCancel` から autoStop を外す → テスト 2 が RED
- M3: `deliveredIdentifiersToRemove` が `includingAutoStop` を無視して常に autoStop を含める → テスト 3 が RED
- M4: 常に含めない → テスト 4 が RED

- [ ] **Step 6: 全体のテスト**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && make tests 2>&1 | tail -30`
Expected: `** TEST SUCCEEDED **` があり、`** TEST FAILED **` が無い

- [ ] **Step 7: Commit**

```bash
git add app/LeafTimer/Components/DefaultNotificationScheduler.swift app/LeafTimerTests/NotificationChainBuilderTests.swift
git commit -m "fix: 自動停止の通知を、アプリを開いても通知センターに残す (#235)"
```

### Task 2: Simulator で通知センターに残ることを確かめる（コミットしない）

`UNUserNotificationCenter` を呼ぶ部分はユニットテストの対象外なので、Simulator で確かめる。#224 の throwaway ブランチ `device-check/issue-224` の `DeviceCheckUITests.testBackgroundAutoStopAfterFourCycles`（作業 5 分・休憩 1 分・背面で 4 回 → 約 24 分）を使う。

- [ ] **Step 1:** scratchpad に detached worktree を作り、この branch の HEAD に `git show device-check/issue-224:app/LeafTimerUITests/DeviceCheckUITests.swift` を重ねる。`Pods/`（`bundle exec pod install`）と `Keys.plist` / `GoogleService-Info.plist` をコピー
- [ ] **Step 2:** 一時の記録を足す: `TimerViewModel.willEnterForeground` の最後で `UNUserNotificationCenter.current().getDeliveredNotifications` の ID を `NSLog("probe235 delivered=%@", ...)` で出す（1 秒後に 1 回）
- [ ] **Step 3:** scheme `LeafTimerDeviceChecks`・`-only-testing:LeafTimerUITests/DeviceCheckUITests/testBackgroundAutoStopAfterFourCycles` を、文字サイズ標準（`-UIPreferredContentSizeCategoryName UICTContentSizeCategoryL`）と AX5 の 2 回回す（background、約 25 分ずつ）
- [ ] **Step 4:** `xcrun simctl spawn <udid> log show --predicate 'eventMessage CONTAINS "probe235"'` で、アプリを開いた後の `delivered` に `jp.ema.LeafTimer.autoStop` があることを読む。比較のため master の HEAD でも 1 回回し、無いこと（今の不具合）を読む
- [ ] **Step 5:** worktree を片付ける（`git worktree remove`）。結果は PR 本文に書く。回せなかった場合は「未確認」と書く

### Task 3: 計画を archive へ移して PR を作る

- [ ] **Step 1:** `git mv docs/superpowers/plans/2026-12-07-issue-235-keep-autostop-notification.md docs/superpowers/plans/archive/` と、specs も同じく `archive/` へ。commit
- [ ] **Step 2:** `git diff master | cat -e` で触っていない行の行末スペースが消えていないか確かめる
- [ ] **Step 3:** `git fetch && gh pr list --state all --head fix/issue-235-keep-autostop-notification` で既存 PR が無いことを確かめ、push して `gh pr create`。本文は `Fixes #235`（merge だけで受け入れを確かめられるため）、Task 2 の結果、やらないこと（AX の 1 行・VoiceOver・#215）
