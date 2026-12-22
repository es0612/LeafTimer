# #268 Firebase Analytics にイベントを送る Implementation Plan

**Goal:** 集中・休憩の操作と設定の変更を Firebase Analytics に送る。対象はアプリ側の実装とテストだけ (#268 の進め方 1・2)。GA4 への到達確認 (DebugView) と GA4 MCP の設定は Mac の作業なので含めない。

**Architecture:** 送るイベントを `AnalyticsEvent` (名前と値だけの純粋な型) に集め、送り先は `AnalyticsLogging` の後ろに置く。`TimerViewModel` / `SettingViewModel` の既定値は何も送らない `DisabledAnalyticsLogger` にし、`SceneDelegate` だけが `FirebaseAnalyticsLogger` を渡す。テストと Preview から Firebase に送らないため。

**Spec:** issue #268 の本文と、2026-12-21 のコメント (イベントの一覧は案 1 のとおり。プライバシーの申告は変更なし)

## イベントの決め方

| イベント | いつ送るか | 値 |
| --- | --- | --- |
| `focus_start` | 作業が始まる・再開するたび (START、休憩の後の自動の開始) | なし |
| `focus_complete` | 作業を最後まで終えた | なし |
| `focus_cancel` | 作業中に STOP を押した (後で再開すれば `focus_start` がもう 1 回出る) | `elapsed_seconds` |
| `break_start` | 休憩が始まる・再開するたび | なし |
| `break_skip` | 休憩中に STOP を押した (休憩を飛ばす専用の操作は無い) | なし |
| `setting_change` | 設定の値が実際に変わった | `setting` / `value` |

- 個人を特定する値と自由入力の文字は送らない。
- 背面でまたいだフェーズは、前面に戻ったときにまとめて送る (送信時刻は戻った時刻になる)。
- 自動停止 (#224) は手で止めたのではないので `focus_cancel` / `break_skip` にしない。
- 稼働中のリセットは、作業が続いているので何も送らない。

## Review Focus

1. 前面の切り替えと、背面から戻ったときで、同じ流れなら同じイベント列になる
2. 4 回目の後の自動停止で、5 回目の `focus_start` を送らない
3. 同じ値を選び直したとき・オンボーディングの記録では `setting_change` を送らない
4. テストが本物の Firebase に送らない

## Tasks

- [ ] `LeafTimer/Analytics/AnalyticsEvent.swift`・`AnalyticsLogger.swift` を足し `make add-file` で配線する
- [ ] `TimerViewModel` / `SettingViewModel` から送り、`SceneDelegate` で本物を渡す
- [ ] `LeafTimerTests/AnalyticsEventTests.swift` で操作ごとのイベントを守る
- [ ] plan を `archive/` へ移してから PR を作る
