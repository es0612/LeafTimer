# #228 実機テストの仕組みを LeafTimer で使えるようにし、#223・#216 を実機で確かめる（設計）

## なぜ
- 1.6.3 の提出前、「設定から戻る流れ」などを実機で確かめる仕組み（グローバルスキル `ios-device-check`）が LeafTimer では動かず、オーナーが TestFlight で確かめた
- #228 の物差し: 次のリリースの提出前チェックで、オーナーに渡す実機の項目が「TestFlight での起動」だけになること（画面の流れは Claude が iPhone で回す）
- PO の判断（2026-12-01）: 仕組みを作るだけで止めず、validating の #223・#216 をこの回で Claude が実機で確かめ、根拠を付けて close するところまでやる（大胆案）

## 案と選んだもの
- **採用: 仕組み＋#223・#216 の実機確認**。スクリプトを広げ、UI テストのターゲットを足し、UI テスト 2 件をペアリング済みの iPhone で回す
- 案 A（仕組みと UI テスト 1 件）: issue どおり。確認は次のリリースまで先送りになる
- 案 B（スクリプトだけ）: 既存の `LeafTimerTests` を実機で回せるだけ。画面の流れは確かめられず、物差しに届かない

## 今の状態（2026-12-01 に確認）
- `device-check.sh` は `git worktree add --detach` した作業コピーで、`xcodebuild build-for-testing -project` を実行する（`~/.claude/skills/ios-device-check/device-check.sh:96,114,133`）。アプリの ID だけを `<id>.dev` に置き換えて、App Store 版とデータに触れない
- LeafTimer で足りないもの:
  - CocoaPods の workspace（`app/LeafTimer.xcworkspace`）でビルドする必要がある。`app/Pods/` は git 管理外（0 ファイル）なので、worktree には無い
  - git 管理外の `app/Keys.plist`・`app/GoogleService-Info.plist`（pbxproj の Resources に入っている）が worktree に無い
  - UI テストのターゲットが無い（ターゲットは `LeafTimer` と `LeafTimerTests` だけ）
- LeafTimer には entitlements も拡張機能も無い。ID の置き換えは `jp.ema.LeafTimer` の 2 か所（Debug / Release）で済む
- 共有 scheme `LeafTimer` のテストは全ターゲットを回す。`make unit-tests` は `-only-testing` を使わずに `build test` する（`app/Makefile:27-35`）
- ペアリング済み: iPhone 16 Pro（iOS 27.2.1、`available (paired)`）。手元の Xcode は 26.6
- `~/.claude/skills/` は git 管理外（factory #1 が未着手）。スクリプトの変更は PR のレビューを通らない

## 目標
1. `device-check.sh` で LeafTimer の UI テストを実機で回せる
2. HiraganaMatchingGame の今の使い方（`--project` だけ）は、引数を変えずにそのまま動く
3. #223 と #216 を実機の UI テストで確かめ、結果（スクショ・合否）を根拠にして close する

## やらないこと
- UI テストを CI（`pr-tests`）や `make tests` で回すこと。理由: 所要時間と、Simulator での不安定さが未確認
- Xcode Cloud の workflow を変えること
- #211（和暦の端末で更新前のデータが要る）の確認。オーナーに渡すか、確かめられないと記録する
- TestFlight のバイナリを確かめること（手元の Xcode 26.6 でビルドしたものは、提出したビルドとは別物）

## 壊してはいけないもの（anti-goals）
- 実機の App Store 版 LeafTimer と、そのデータ（家族の記録）。必ず `.dev` の ID で入れ、終わったら消す
- `make tests` と CI の時間と結果
- HiraganaMatchingGame での `device-check.sh` の使い方

## 設計

### 1. `device-check.sh` を広げる（グローバルスキル）
- 新しい引数（どれも省略できる。省略時は今と同じ動き）:
  - `--workspace <worktree からの相対パス>`: あれば `build-for-testing` と `test-without-building` を `-workspace` で実行する。`--project` は引き続き必須（ID を置き換える pbxproj の場所に使う）
  - `--setup "<コマンド>"`: worktree を作り、ID を置き換えた後、ビルドの前に worktree のルートで 1 回実行する。失敗したら止める。LeafTimer では `cd app && bundle exec pod install`
  - `--copy <元のファイル>:<worktree からの相対ディレクトリ>`（複数可）: git 管理外のファイルをコピーする。`--inject` と同じ形で、コピー先のディレクトリが無ければ止める
- `config.env` に `WORKSPACE` も書き、`run` で使う
- 変更の前に、今のスクリプトを `device-check.sh.bak-2026-12-01` として同じフォルダに残す
- SKILL.md の Workflow に LeafTimer の例（workspace と秘密ファイル）を 1 つ足し、Status に「2 つ目のアプリ（CocoaPods）で動いたか」を書く

### 2. LeafTimer に UI テストのターゲットを足す
- ターゲット名 `LeafTimerUITests`（`com.apple.product-type.bundle.ui-testing`、テスト対象は `LeafTimer`）。ID は `jp.ema.LeafTimerUITests`
- 足し方は手で pbxproj を書かず、xcodeproj gem（`app/Gemfile.lock` の 1.28.1）の one-off スクリプトで行う。受け入れは `make precheck`（`pbxproj-structure-check` を含む）と、`bundle exec pod install && make sort` を 2 回回して pbxproj が変わらないこと（`leaftimer-xcode-deps` の target 削除と同じ考え方）
- 共有 scheme `LeafTimer` には足さない。新しい共有 scheme `LeafTimerDeviceChecks`（ビルドは `LeafTimer`、テストは `LeafTimerUITests` だけ）を作る。これで `make unit-tests` と CI は今のまま
- Podfile には足さない（UI テストは Pods を使わない）。`pod install` が警告なしで通ることを確かめる

### 3. UI テスト 2 件
- 共通: 起動引数 `-hasSeenOnboarding YES` でオンボーディングを飛ばす。ATT や通知の許可のダイアログは `addUIInterruptionMonitor` で「トラッキングしないように要求」「許可しない」側を押す（プライバシーを守る側）。各手順でスクショを `XCTAttachment` に残す
- `testChangingWorkTimeWhileStoppedUpdatesRemaining`（#223）: 新しく入れた状態で残り時間が `25:00` であることを確かめる → 歯車 → 作業時間を別の値（例 30 分）にする → 戻る → 残り時間がその値になる
- `testRateButtonOpensAppStore`（#216）: 設定の「このアプリを評価する」を押す → App Store アプリ（`com.apple.AppStore`）が前面になる（`wait(for: .runningForeground, timeout:)`）
- 画面の要素は、まず表示中の文言や accessibility label で探す。見つけにくいときだけ、アプリ側に `accessibilityIdentifier` を足す（足したら既存のテストが通ることを確かめる）

### 4. 実機で回す
- `device-check.sh build`（電話は要らない）→ ビルドが終わってからオーナーにロック解除を 1 回頼む → `run --wait-unlock` → スクショを `SendUserFile` でオーナーのスマホへ送る → `cleanup`
- 「初めてのアプリ」の扱い（SKILL.md）: 電話に `.dev` のアプリと UI テストのランナーが入り、開発者アカウントに新しい App ID が登録される（`-allowProvisioningUpdates`）。ロック解除を頼む質問に、これを書く
- 結果を #223・#216 にコメントし、合格なら close する。「手元の Xcode 26.6 でビルドしたもので確かめた（TestFlight のビルドではない）」と書く

## 確かめ方
- スクリプト: HiraganaMatchingGame で、今の引数のまま `build` が通る（電話なし。2 周目の確認として、LeafTimer の後にもう一度回す）
- スクリプト: `--workspace` などを付けた LeafTimer の `build` が通る
- 壊れた入力: `--copy` の元が無い、`--setup` が失敗する、のそれぞれで止まる（`ERROR:` を出して終了コードが 0 以外）
- LeafTimer: `make tests` の件数が 286 件 + 識別子のテスト（`DeviceCheckIdentifierTests` の 2 件）= 288 件、2 skipped、0 failures。UI テストが入っていないこと
- 実機: 2 件の UI テストが通り、スクショで画面を確かめる。`.dev` のアプリとランナーが電話から消えている（`UNINSTALLED`）

## 未確認（作業の中で確かめる）
- `.dev` の ID で起動したとき、`GoogleService-Info.plist`（`BUNDLE_ID` は `jp.ema.LeafTimer`）を読んだ Firebase がどう振る舞うか。落ちるなら、`--copy` でテスト用に ID を書き換えたコピーを使う
- 実機で、UMP の同意画面が出るか（日本では出ない想定）
- `-only-testing` で新しい scheme のテストを選べるか

## Claude が決めたこと（builder check の質問への答え）
- **ビルドする commit**: このブランチ（`feat/issue-228-device-check`）で UI テストのターゲット・scheme・テストを commit してから、`--ref HEAD` で `build` する（worktree には commit 済みのものしか入らない）。#223（PR #226）と #216（PR #219）の修正は master に入っているので、このブランチにも入っている
- **#216 の合格の条件**: `com.apple.AppStore` が前面になること。universal link が Safari で開いた、確認のダイアログが出た、などで合格しなかったら、スクショを根拠にして「何が開いたか」を issue に書き、テストの条件を見直す（App Store ID は `Info.plist:33` に `1520649806` が入っている）
- **画面の要素の探し方**: 文言は端末の言語で変わるので、テストが使う 5 つ（歯車・作業時間の選択・残り時間・評価ボタン・設定の完了ボタン。計画を書くときに、設定から戻るための完了ボタンを足した）にアプリ側で `accessibilityIdentifier` を足す。足した後に `make tests` が失敗 0 のままであることを確かめる（件数は識別子のテスト 2 件を足して 288 件）
- **署名**: 新しいターゲットの `DEVELOPMENT_TEAM` はアプリと同じにする。ランナーの ID `jp.ema.LeafTimerUITests` はそのまま使う。署名やプロビジョニングで失敗したら、エラー文をそのまま報告して止める
- **Firebase**: まず `.dev` のまま 1 回回す。起動直後に落ちたら、`--copy` で `BUNDLE_ID` を `.dev` に書き換えたコピーを使う（元のファイルは変えない）
- **広告**: `build-for-testing` は Debug ビルドなので、Google のテスト用の広告 ID が使われる（`KeyManager.swift:25`）。さらに起動引数 `-HideAds` で広告を出さない
- **スクリプトの確かめ方**: `bash -n`、HiraganaMatchingGame での今の引数の `build`、壊れた入力 2 つ（`--copy` の元が無い、`--setup` が失敗する）を回し、出力を #228 のコメントに残す。バックアップは 1 つで足りる
- **秘密ファイルと作業フォルダ**: `--work` は scratchpad（リポの外）に置く。`cleanup` の後の `dd/`・`out/` にはビルドしたアプリが残るが、scratchpad は session ごとで、リポには入らない
- **ATT・通知の許可**: 起動直後に `app.tap()` を 1 回入れて、`addUIInterruptionMonitor` を発火させる。`.dev` の許可は、最後にアプリを消すときに一緒に消える

## 作り手に任せること
- スクリプトの引数の細かい書き方、`config.env` の形
- UI テストでの要素の探し方と待ち方
- xcodeproj gem のスクリプトを残すか（残すなら `app/bin/` に置き、テストを付ける）
