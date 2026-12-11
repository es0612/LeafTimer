# #258 割り込みの後に作業の音を鳴らし直す（短い設計）

- 日付: 2026-12-11 / 状態: PO 承認済み（チャットの選択で「案 A で進める」）
- Refs #258, #240, #242, #224, #235

## なぜ
作業中（雨などの音）に電話・Siri・アラームが入ると、OS が音のセッションを止める。`DefaultAudioManager` は割り込みの通知を
1 つも受けていない（`interruptionNotification` などの購読は grep で 0 件）ので、割り込みが終わっても `play()` を呼び直さない。
同じフェーズのまま前面に戻ったときも、`TimerViewModel.handleWillEnterForeground` は残り秒数だけを直して音には触らない。
次に音が鳴るのは、休憩から作業への切り替えか、設定・履歴から戻ったときになる。

実機では未再現（コードと Apple の文書からの導出）。直す前の再現は、提出前のチェック表の耳の項目として確かめる（下の「確かめ方」）。

## 目標 / やらないこと
- 目標: 割り込みが終わった後、またはアプリを開いた後に、作業中なら作業の音が戻る（物差し: 1.6.5 の実機で、着信を切った後
  5 秒以内に作業の音が戻る）
- やらないこと: 割り込みの間にタイマーを止める／イヤホンを抜いたとき（route change）の扱い／`mediaServicesWereReset` の扱い／
  iOS 27 の新しい通知への移行
- 壊さないもの: 休憩明けのアラームを鳴らしたまま作業の音を始める動き（#240）／STOP・作業の終わり・休憩中は作業の音を鳴らさない／
  背面からの追いつき（`PhaseReconciler`）と通知の予約

## 出典（2026-12-11 に `curl` で原文を取得）
- Apple「Handling audio interruptions」: 電話などのシステムの通知は、有効な音のセッションに割り込む。iOS 26 以前に配るときは
  `interruptionNotification` を受け、`.ended` で `shouldResume` が付いていれば再生を再開する。iOS 27 以降は新しい通知
  （`resumptionRecommendationNotification`）が推奨で、従来の通知は「later releases」で非推奨になる
- Apple「interruptionNotification」: iOS 6.0 以降で使える（iOS の終わりの版の記載なし）。メインスレッドで届く。
  アプリが suspend されて戻ったときは、遅れて `.began` が届く
- 手元と CI の Xcode は 26.6（iOS 26 の SDK）。提出するビルドは Xcode Cloud の Xcode 27.2。`IPHONEOS_DEPLOYMENT_TARGET` は 17.0

## 案（検討したもの）
1. **割り込みの終わりで鳴らし直す + アプリを開いたときにも鳴らし直す（採用。PO が選択）**。`shouldResume` が付かない割り込みや、
   suspend で `.ended` が届かなかった場合でも、アプリを開けば音が戻る
2. 割り込みの終わりだけ: 触るのは `DefaultAudioManager` だけ。`shouldResume` が付かない割り込みでは次の作業まで無音
3. iOS 27 の新しい通知を使う: 手元と CI の Xcode 26.6 でコンパイルできない

## 設計（案 1）
- `DefaultAudioManager` が「作業の音を鳴らしているはずか」を覚える: `start()` / `startAfterBreak()` で true、
  `stop()` / `finish()` / `finishBreak()` で false
- `AudioManager` に `resumeWorkingSoundIfNeeded()` を足す: 「鳴らしているはず」のときだけ、セッションを有効にして作業の音を
  `play()` する。アラーム（`stopAudioPlayer`）には触らない（`start()` は鳴っているアラームを止めるので使わない）
- `DefaultAudioManager` は `interruptionNotification` を購読する（`NotificationCenter` は init で注入できる。既定は `.default`）。
  `.ended` で `shouldResume` が付いているときだけ `resumeWorkingSoundIfNeeded()` を呼ぶ。`.began` と、`shouldResume` の無い
  `.ended` では何もしない（「再開しないで」と言われたら自動では鳴らさない）
- `TimerViewModel.handleWillEnterForeground`: 稼働中で、フェーズをまたいでいないとき（`guard crossed else` の中）に
  `audioManager.resumeWorkingSoundIfNeeded()` を呼ぶ。休憩中は「鳴らしているはず」が false なので鳴らない
- 新しい Swift ファイルは作らない（テストは既存の `AudioSystemVerificationTests.swift` と
  `TimerNotificationIntegrationTests.swift` に足す）

## 確かめ方
- ユニットテスト（Simulator）: 作業の音のプレイヤーを `pause()` して割り込みに見立て、注入した `NotificationCenter` に通知を
  流して `isPlaying` を読む
- 実機（人・耳。1.6.5 の提出前のチェック表にまとめる）: ストアの 1.6.4 で「着信 → 切る → 無音」を 1 回、TestFlight の 1.6.5 で
  「着信 → 切る → 音が戻る」を 1 回

## 未確認
- iOS 27 の実機で、従来の `interruptionNotification` が届くか（上の耳の項目で分かる）
- `.mixWithOthers` のセッションが電話で止まるか（同上）
- 背面で音が止まった後、OS にアプリを止められるか。止められても、予約済みの通知と、前面に戻ったときの追いつきは今の仕組みで動く
- Simulator で本物の割り込みを起こせるか（試していない）

## builder に任せること
- フラグ・テストの名前
- 通知を受ける queue の指定（メインスレッドで届くので、テストが同期で読める形にする）
