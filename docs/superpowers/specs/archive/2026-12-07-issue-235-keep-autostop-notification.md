# #235 自動停止の通知を、アプリを開いても消さない（短い設計）

- 日付: 2026-12-07 / 状態: PO 承認済み（チャットの選択で「この設計で進める」）
- Refs #235, #224

## なぜ
背面で作業 4 回の後の休憩が終わると、最後の通知「止めました」が届く。アプリを開くと
`willEnterForeground` → 追いつき (`PhaseReconciler`) → `autoStop()` → `stopRunning()` →
`notificationScheduler.cancelAll()` が呼ばれ、`removeDeliveredNotifications` で届いたその通知を
通知センターから消す（`DefaultNotificationScheduler.swift` の `cancelAll`）。文字がアクセシビリティサイズ
（AX1〜AX5）のときは画面の 1 行も出さない（`TimerView.showsAutoStopNotice`）ので、止まった理由がどこにも残らない。

## 目標 / やらないこと
- 目標: 自動停止の後にアプリを開いても、届いた「止めました」の通知が通知センターに残る（issue の物差し:
  AX サイズでも止まった理由が分かる手段が 1 つ以上ある）
- やらないこと: AX サイズで画面の 1 行を戻す／VoiceOver の読み上げを足す／通知を許可していない人への対応（#215）

## 案（検討したもの）
1. **「止めました」の通知だけ ID を分け、止める処理では届いたものを消さない（採用）**。トリアージで決めた案。変更は通知の
   スケジューラだけに閉じ、ViewModel の呼び出しは変えない
2. `cancelAll` から `removeDeliveredNotifications` をやめる: 作業の終わり・休憩の終わりの古い通知も残り、#120 の掃除が戻る
3. AX サイズで画面に 1 行を出す別の置き方: SE × AX5 であふれた（PO の判断で出さないことにした）。見た目の判断が要る

## 設計（案 1）
- 「止めました」の entry（`titleKey == "notification.autoStop.title"`）の通知 ID を `jp.ema.LeafTimer.autoStop` にする。
  ほかは今と同じ `jp.ema.LeafTimer.phase.<index>`
- `cancelAll()`（手動 STOP・自動停止・起動時の掃除）: 予約済みは phase の全 ID + autoStop を消す。届いたものは
  phase の全 ID だけを消し、autoStop は残す
- `scheduleChain`（稼働中にだけ呼ばれる: START・フェーズの切替・前面に戻ったとき・設定から戻ったとき）: 予約済みと
  届いたものの両方で、phase の全 ID + autoStop を消してから予約する（前の回の「止めました」を残さない）
- ID の決め方と、消す ID の一覧は `DefaultNotificationScheduler` の static な純粋関数にし、XCTest で確かめる。
  `UNUserNotificationCenter` を呼ぶ部分は今までどおりテストの対象外（Simulator で確かめる）

## builder に任せること
- 関数名・テストの名前
- Simulator での確かめ方（作業 5 分・休憩 1 分を背面で回すか、通知の ID を直接読むか）
