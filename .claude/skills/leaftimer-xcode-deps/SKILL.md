---
name: leaftimer-xcode-deps
description: Use when touching LeafTimer's Xcode project or dependencies — adding/removing Swift files or targets (pbxproj), Podfile / Podfile.lock / Gemfile / Gemfile.lock, SPM Package.resolved, CI install steps for CocoaPods/Bundler, ruby checkers wired into make, secrets for Dependabot PRs, adding keys to Info.plist, adding or checking Firebase Analytics / GA4 events (including the privacy policy text), or choosing a test framework / test pod version.
---

# LeafTimer Xcode 構成・依存

CLAUDE.md ルール 26 / 27 / 28 / 29 / 43 の実体。各項目の事故経緯は `docs/claude-lessons-archive.md` の「#171 で CLAUDE.md から退避したルール全文」節にある。

## CI の依存 install (ルール 26)

- マネージド CI runner は CocoaPods / Bundler 等の preinstall を保証しない。CI hook の冒頭で `set -euo pipefail` 配下の明示 install を先頭に置く。
- CocoaPods は `app/Gemfile.lock` で固定し、常に `bundle exec pod …` で動かす。Ruby は `app/.ruby-version`。CI は `ruby/setup-ruby@v1` の `working-directory: app` + `bundler-cache: true` が両方を読む。
- 素の `pod` / `gem install cocoapods` / `pod _<ver>_` に戻さない。macos runner の `pod` は brew ruby の RubyGems binstub で常に最新 install 版を activate するため、lock 版へ downgrade できない。
- Gemfile.lock と Podfile.lock の `COCOAPODS:` 行の一致は `make cocoapods-lock-check` (tests チェーン内) が守る。
- Xcode Cloud の `ci_post_clone.sh` は master 限定トリガーで PR 検証できない。#147 で brew の `ruby@3.4` (keg-only、PATH 先頭) + `bundle exec pod install` に移した (Xcode Cloud には brew の cocoapods 1.17.0 が preinstall 済みで、素の `pod` は lock の 1.16.2 とずれていた。build 45 のログで確認)。受け入れは merge 後の Xcode Cloud ログの `cocoapods via bundler: 1.16.2` 行で見る。

## worktree でビルドする時

- `Keys.plist` と `GoogleService-Info.plist` は git に入っていないので、worktree には無く、そのままだとビルドが必ず失敗する。`git worktree add` の直後に、本体の `app/` 配下から同じパスへコピーする。中身は認証情報なので表示・commit しない。worktree を消す時はコピーも一緒に消す (2026-12-18)。
- worktree の `pod install` が文字コードのエラーで止まったら、`LANG=en_US.UTF-8` を前置して流し直す (2026-12-18)。

## 計測 (Firebase Analytics) のイベントを足す・確かめる時

- 集計で使うパラメータは、配信の前に GA4 のカスタム定義へ登録する。登録より前のデータには付かない (2026-12-29 #268)。
- 届いたかを見る時は、先に TestFlight のビルド番号で、そのイベントが入ったビルドかを確かめる (版番号だけでは分からない)。操作のあとホーム画面に戻してから GA4 のリアルタイムを見る (Firebase はイベントをためて、裏に回った時に送る)。集計の画面に出るのは翌日以降 (2026-12-29)。
- 届かない時は、同じ操作をもう一度してもらって結果を見るまで、原因を断定せず「未確認」と書く。「ビルドに入っていない」という見立てを先に出して外した (2026-12-29)。
- 計測を足す版では、App Store の申告だけでなく、公開中のプライバシーポリシー (note の記事) と説明文も同じ版で直す。1.6.5 では「端末内のみ保存」の文が残っていて、提出の直前に気づいた。`docs/ver1_2/privacy-policy.md` は古い写しで、公開先ではない (2026-12-31)。

## Dependabot の PR と secrets

- Dependabot が作る PR の Actions は、Actions 用の secrets を読めない。`pr-tests.yml` が使う `KEYS_PLIST_BASE64` / `GOOGLE_SERVICE_INFO_PLIST_BASE64` は、Dependabot 用の secrets にも同じ名前で登録してある (2026-11-18、#204)。workflow に secret を足したら、Dependabot 側にも登録する。
- 値は認証情報なので Claude は扱わない。ユーザーに `! base64 -i <file> | tr -d '\n' | gh secret set <NAME> --app dependabot` を貼って実行してもらう。
- 登録したら `gh secret list --app dependabot` で名前があるかを確かめ、PR に `@dependabot recreate` とコメントして CI を回し直す。merge してよい根拠は、`pr-tests` が実際に走って緑になったことにする (secrets 不足のときは早い段階で落ちる)。
- `claude-review` は bot の actor を拒否して落ちるが、merge に必須のチェックは `pr-tests` だけ (#214)。

## make に ruby checker を足す時 (ルール 27)

- Apple 同梱外の gem を `require` するなら `rescue LoadError` でガードし、gem 不在でも green を維持する。
- ただしガードは CI で silent green を生みうる。`bundler-cache: true` は gem を `app/vendor/bundle` に隔離し自身の Ruby を PATH 先頭に置くため、素の `ruby bin/*.rb` は lock の gem を `require` できずガードが黙って skip する。
- CI では `bundle exec make tests` のように make ごと bundle exec で包み、ガード付き checker の ✅ 行の存在と `skipped` 行の不在を受け入れ基準に入れる。

## pbxproj (ルール 28)

- 新規 Swift ファイルの配線は手編集せず `make add-file FILE=<project 相対パス> TARGET=app|test|uitest` を使う (sort + precheck まで自動、idempotent)。TARGET は必須 — app/test の取り違えは「テストが本番バイナリに入る」事故になる。
- 配線 (pbxproj 差分) はそのファイルを追加する commit 自体に含める。後送りすると task review で指摘され fix round が 1 つ増える。
- 未配線の .swift が複数あると `make add-file` を `&&` で連結できない (1 回目の内部 precheck が 2 つ目を orphan 判定して exit 2)。1 ファイルずつ実行する。
- orphan (target 未 attach) は `make precheck` が検出する。扱いは liveness grep でなく「放棄 → 削除 / 配線忘れ → attach」の意図判断で決める (材料: git log の最終更新時期 + live 等価実装の有無)。意図的な orphan は `ruby bin/xcode-precheck.rb --update-baseline` で baseline に追加する。
- target 削除も手編集せず xcodeproj gem の one-off で行う。`target.remove_from_project` は `XCBuildConfiguration` と `TargetAttributes` を連鎖削除しないので、受け入れは文字列 grep でなく構造検査 (`make pbxproj-structure-check`、precheck 内) で行い、`pod install && make sort` を 2 回回して pbxproj が安定することを確認する。
- SPM 参照の除去も同じ gem の one-off: `frameworks_build_phase.remove_build_file` → `package_product_dependencies.delete` + `remove_from_project` → `root_object.package_references.delete` + `remove_from_project`。検証は fresh な `-derivedDataPath` で `xcodebuild test` を回し、`SourcePackages/checkouts` が生成されないことを実測する (既定 DerivedData の stale な SPM 成果物がリンク切れを隠す)。

## Info.plist にキーを足す時

- `plutil -insert` / `-replace` を使わず、Edit で該当行だけ足す。`plutil` は書き出し時に既存キーも並べ替えるので、1 キーの追加でも別のキーが動いた差分になる (2026-11-28 実測: `-insert` 1 回で `NSUserTrackingUsageDescription` が移動し 変わった行は 6 行)。
- 変更後は `git diff --stat` で、足した行数だけの差分か確かめる。

## SPM の Package.resolved (ルール 29)

- `app/.gitignore` の `*.xcworkspace` は `xcshareddata/swiftpm/Package.resolved` を巻き込む。SPM 依存の追加・更新時は `git status` に `Package.resolved` が出るか確認し、出なければ `git add -f` するか `.gitignore` に `!**/Package.resolved` を足す。

## テストフレームワークと test pod (ルール 43)

- 新規テストは XCTest、View 構造の検証は ViewInspector。Quick/Nimble (`*Spec.swift`) は新規追加禁止・既存は据え置き (一括移行しない)。`OnboardingViewSpec` は既に XCTest。
- ViewInspector 0.10.3 は `.environment(\.dynamicTypeSize, …)` を inspect する View の `@Environment` に届けられない (#224 で実測。注入しても AX5 のテストが RED のまま。0.10.5 では未確認)。文字サイズで出し分ける条件は static 関数に出して関数をテストし (`StatChip.usesVerticalLayout` #113 / `TimerView.showsAutoStopNotice` #224)、View からその関数を呼ぶ 1 行は Simulator で見る (テストでは覆えない)。
- `app/Podfile` の制約は 2 段構え: Quick `~> 7.6` / Nimble `~> 13.7` は major 越えだけを止める optimistic 制約。ViewInspector は strict pin `'0.10.5'` (patch 差だけで accessibility テストの結果が変わった実績があるため、patch も明示的な Podfile 編集にする)。0.10.3 は iOS 27.2 の Simulator で設定画面の識別子を「Possible blockers: AccessibilityImageLabel」で見つけられず、手元の `make tests` (`OS=latest` が 27.2 を選ぶ) だけが落ちた (#248)。上げたら 26.5 (CI) と 27.2 (手元) の両方で全件を回し、件数を CI と比べる。
- `~>` は patch を固定しない (`~> 7.6` = `>= 7.6, < 8.0`)。Quick/Nimble の patch を止めているのは `Podfile.lock` だけ。
- 引数なしの `bundle exec pod update` と `Podfile.lock` の喪失は lock を無視して解決し直す (`cocoapods-1.16.2/lib/cocoapods/installer/analyzer.rb:934-947` の `update_mode == :all` / `!lockfile` 分岐)。更新は必ず pod を名指しした `bundle exec pod update <pod>` で行う。
