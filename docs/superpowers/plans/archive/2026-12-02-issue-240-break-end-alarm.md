# #240 休憩の終わりのアラームを止めない Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 休憩 → 作業の切り替えで、`finishBreak()` が鳴らしたアラームを作業の音の開始で止めないようにする。

**Architecture:** `AudioManager` に `startAfterBreak()`（作業の音を鳴らし、アラームは止めない）を足し、`TimerViewModel.switchBreakState()` の休憩 → 作業だけをそれに替える。`start()`（手の START・設定から戻る・背面から戻る）は変えない。

**Tech Stack:** Swift / AVFoundation / XCTest・Quick/Nimble（既存の spec の修正のみ。新規は XCTest）

**Spec:** `docs/superpowers/specs/2026-12-02-issue-240-break-end-alarm.md`

## Global Constraints

- 入れる版は 1.6.4。`MARKETING_VERSION` は触らない（すでに 1.6.4）
- `start()` の中身は変えない（手で START を押したときは鳴っているアラームを止める）
- #224 の自動停止の経路（`updateTime()` の `finishBreak()` → `autoStop()`）は変えない
- 新しい Swift ファイルは作らない（既存のテストファイルに足す。ルール 28 の `make add-file` は不要）
- PR 本文は `Refs #240`（耳で聞く確認が merge 後のため。`Closes` は書かない）
- 成否はルール 1 の出力マーカーで判定する（`** TEST SUCCEEDED **` があり、`** TEST FAILED **` がない）

## 実測済みの前提（2026-12-02、iPhone 17 Simulator・OS latest）

一時的なテストで `Mirror` から `DefaultAudioManager` の `stopAudioPlayer` を読み、次の値を得た（テストは戻し済み）。

| 操作 | `stopAudioPlayer.isPlaying` |
|---|---|
| `setUp("rain1")` → `finishBreak()` | `true` |
| 続けて `start()` | `false`（不具合の再現） |
| `setUp("noSound")` → `finishBreak()` | `true` |

## Review Focus

1. 作業の音が「なし」（`noSound`）の設定でも、休憩の終わりのアラームが鳴り続ける → Task 1 の `testStartAfterBreakKeepsAlarmWithNoSound`
2. 手で START を押したときは、鳴っているアラームが止まる（`start()` の回帰） → Task 1 の `testStartStillStopsRingingAlarm`（実装前から通る番人なので、mutation で RED を見る）
3. #224 の自動停止（作業 4 回の後の休憩の終わり）では、作業の音を始めない → Task 1 で `testForegroundStopsAfterFourCycles` に `startAfterBreakCallCount` が増えないことを足す
4. 背面から戻ったときの一括で自動停止したときも、作業の音を始めない → Task 1 で `testReconcileStopStartsNoAudioAndNoChain` に同じ assertion を足す
5. アラームが鳴っている約 6 秒の間に設定・履歴の画面から戻ると、`TimerView.onAppear` → `readData()` → `setUp()` がアラームのプレイヤーを作り直すため止まる（作業の終わりのアラームも同じ。前からの動きで、今回悪くなってはいない。final review で原因を `start()` から訂正）→ 既知の制限。テストは足さず、PR 本文に書く

---

### Task 1: `startAfterBreak()` を足し、休憩 → 作業で使う

**Files:**
- Modify: `app/LeafTimer/Components/DefaultAudioManager.swift`（protocol `AudioManager`・`DefaultAudioManager`）
- Modify: `app/LeafTimer/ViewModel/TimerViewModel.swift:220-230`（`switchBreakState()`）
- Modify: `app/LeafTimerTests/SpyAudioManager.swift`
- Test: `app/LeafTimerTests/AudioSystemVerificationTests.swift`（末尾に 3 件）
- Test: `app/LeafTimerTests/TimerCoreLogicSpec.swift:157-166`（既存 1 件を書き換え）
- Test: `app/LeafTimerTests/TimerNotificationIntegrationTests.swift`（既存 2 件に assertion を足す）

**Interfaces:**
- Produces: `protocol AudioManager { func startAfterBreak() }`（他のメソッドは今のまま）
- Produces: `SpyAudioManager.startAfterBreakCallCount: Int`、`SpyAudioManager.calls: [String]`（各メソッドが自分の名前 `"start"` / `"stop"` / `"finish"` / `"finishBreak"` / `"startAfterBreak"` / `"vibration"` / `"setUp"` を呼ばれた順に append する）

- [ ] **Step 1: 失敗するテストを書く**

`AudioSystemVerificationTests.swift` の末尾（クラスの外）に extension で足す。`Mirror` で `stopAudioPlayer` を読む private helper `alarmPlayer(of: DefaultAudioManager) -> AVAudioPlayer?`（`label == "stopAudioPlayer"` の値を `as? AVAudioPlayer`）を同じ extension に置く。

- `testStartAfterBreakKeepsBreakAlarmPlaying`: `setUp(workingSound: "rain1")` → `finishBreak()` → `startAfterBreak()` → `XCTAssertEqual(alarmPlayer(of: audioManager)?.isPlaying, true)`
- `testStartAfterBreakKeepsAlarmWithNoSound`: `setUp(workingSound: "noSound")` で同じ流れ・同じ assertion
- `testStartStillStopsRingingAlarm`: `setUp(workingSound: "rain1")` → `finishBreak()` → `start()` → `XCTAssertEqual(alarmPlayer(of: audioManager)?.isPlaying, false)`

`TimerCoreLogicSpec.swift` の it「break から work への switch で audio.finishBreak() と audio.start() が走る」を、名前「break から work への switch で finishBreak() の後に startAfterBreak() が走り、start() は呼ばれない」に変え、assertion を次にする:

- `expect(spyAudio.calls) == ["finishBreak", "startAfterBreak"]`（`makeViewModel()` の後・`switchBreakState()` の前に呼ばれた分を除くため、spy に `resetCalls()` を足して switch の直前に呼ぶ）
- `expect(spyAudio.startCallCount) == 0`

`TimerNotificationIntegrationTests.swift`:
- `testForegroundStopsAfterFourCycles`: `let startAfterBreakBefore = spyAudio.startAfterBreakCallCount` を取り、最後に `XCTAssertEqual(spyAudio.startAfterBreakCallCount, startAfterBreakBefore)`
- `testReconcileStopStartsNoAudioAndNoChain`: 同じく `startAfterBreakCallCount` が増えないことを足す

- [ ] **Step 2: RED を確かめる**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && set -o pipefail && make unit-tests 2>&1 | tail -30`（Bash timeout 600000）
Expected: ビルドが `startAfterBreak` / `startAfterBreakCallCount` / `calls` が無いというエラーで失敗する（`** TEST FAILED **` または `error:`）

- [ ] **Step 3: 実装する**

- protocol `AudioManager` に `func startAfterBreak()` を足す
- `DefaultAudioManager.startAfterBreak()`: `activateAudioSessionIfNeeded()` → `workingAudioPlayer?.play()`。`stopAudioPlayer` には触らない。`start()` との違いをコメント 1 行で書く（「休憩の終わりのアラームを鳴らしたまま作業の音を始める (#240)」）
- `SpyAudioManager`: `startAfterBreakCallCount`・`calls`・`resetCalls()` を足し、全メソッドで `calls` に append する
- `TimerViewModel.switchBreakState()` の休憩 → 作業: `audioManager.finishBreak()` の次を `audioManager.startAfterBreak()` にする

- [ ] **Step 4: GREEN を確かめる**

Run: `cd /Users/shinya/workspace/claude/LeafTimer/app && set -o pipefail && make tests 2>&1 | grep -E "Executed [0-9]+ tests|TEST SUCCEEDED|TEST FAILED|Error 6" | tail -4`
Expected: `** TEST SUCCEEDED **`。件数は **291 件**（ベースライン 288 件 + 3、`2 tests skipped`・失敗 0。ベースラインは 2026-12-02 にこのブランチの最初で `make tests` を回して実測。違ったら止めて報告）

- [ ] **Step 5: mutation で番人を確かめる（1 つずつ当てて戻す）**

| mutation | RED になるべきテスト |
|---|---|
| `startAfterBreak()` の末尾に `stopAudioPlayer?.stop()` を足す | `testStartAfterBreakKeepsBreakAlarmPlaying`・`testStartAfterBreakKeepsAlarmWithNoSound` |
| `start()` から `stopAudioPlayer?.stop()` を消す | `testStartStillStopsRingingAlarm` |
| `switchBreakState()` を `audioManager.start()` に戻す | `TimerCoreLogicSpec` の書き換えた it |
| 自動停止の分岐（`updateTime()`）で `autoStop()` の前に `audioManager.startAfterBreak()` を足す | `testForegroundStopsAfterFourCycles` |

Run（各 mutation で）: `cd /Users/shinya/workspace/claude/LeafTimer/app && set -o pipefail && make unit-tests 2>&1 | grep -E "error: -\[|failed|TEST FAILED|TEST SUCCEEDED" | head`
Expected: 表のテストだけが失敗し `** TEST FAILED **`。戻した後 `git diff --stat` が Step 3 の変更だけであること。

- [ ] **Step 6: 差分を確かめて commit**

`git diff | cat -e` で、触っていない空行のインデントが消えていないかを見る（グローバル CLAUDE.md）。

```bash
cd /Users/shinya/workspace/claude/LeafTimer
git add app/LeafTimer/Components/DefaultAudioManager.swift app/LeafTimer/ViewModel/TimerViewModel.swift app/LeafTimerTests/SpyAudioManager.swift app/LeafTimerTests/AudioSystemVerificationTests.swift app/LeafTimerTests/TimerCoreLogicSpec.swift app/LeafTimerTests/TimerNotificationIntegrationTests.swift
git commit -m "fix: 休憩の終わりのアラームを、作業の音の開始で止めない (#240)"
```

### Task 2: plan と spec を archive へ移し、PR を作る

- [ ] **Step 1: archive へ移す（ルール 44）**

```bash
cd /Users/shinya/workspace/claude/LeafTimer
git mv docs/superpowers/plans/2026-12-02-issue-240-break-end-alarm.md docs/superpowers/plans/archive/
git mv docs/superpowers/specs/2026-12-02-issue-240-break-end-alarm.md docs/superpowers/specs/archive/
git commit -m "docs: #240 の plan と spec を archive へ移す"
```

- [ ] **Step 2: 既存 PR を確かめて push・PR 作成（ルール 21）**

Run: `git fetch && gh pr list --state all --head feat/issue-240-break-end-alarm` → 0 件なら `git push -u origin feat/issue-240-break-end-alarm` → `gh pr create`。

PR 本文に入れること: 原因（`start()` の `stopAudioPlayer?.stop()`）・変えたこと・`make tests` の件数と失敗 0・mutation の表と結果・既知の制限（Review Focus 5）・merge 後に確かめること（1.6.4 の TestFlight で、前面で休憩が終わったときにアラームが約 6 秒鳴り、作業の音が同時に始まるのを耳で聞く）・`Refs #240`・`Refs #239`。

merge はこの計画に含めない（ルール 22）。
