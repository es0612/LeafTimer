# LeafTimer v1.6.4 リリースノート

- ステータス: done（2026-12-07 に更新。「配信後に確かめる」の #240・#224・#231 が 2026-12-05 までに close 済み。以下は元の記録: 2026-12-03 05:11 JST に配信。iTunes lookup の `currentVersionReleaseDate` = 2026-12-02T20:11:10Z を 2026-12-05 に確認。残りは下の「配信後に確かめる」3 項目。提出時の記録: 2026-12-02 14:34 ごろ build 63 で審査に提出し、上の表の 3 項目は PO の判断で確かめずに提出した）
- 対象: MARKETING_VERSION 1.6.4（1.6.3 の配信後に `eb581cf` で上げた）。紐付けるビルドは build 63（PR #241 の merge `ef7385a` から Xcode Cloud の `Default` workflow が作成。Xcode 27.2 (27B52)。2026-12-02 に TestFlight で「提出準備完了」を確認）
- 入力元: v1.6.3 タグ以降の merged PR のうちユーザーに見える変更（#234 = #224、#241 = #240）。#238（#228、実機確認用の UI テストのターゲット）と docs は載せない
- `asc-submission-prep` skill が「What's New」節を ASC の「このバージョンの最新情報」に使う
- 説明文・キーワード・プロモーション用テキストは、ja / en とも 1.6.3 の ASC の値が `docs/app-store-metadata.md` と一致（2026-12-02 に SHA-256 で比較）。年齢制限は 7 ステップとも回答済み（同日、閲覧専用で読んだ）

## What's New

### ja

・休憩が終わったときにも、アラームが鳴るようにしました
・作業を4回終えたあとの休憩が終わると、タイマーが自動で止まるようにしました
・タイマーを止め忘れても、離れていた間の回数がまとめて「今日」に数えられないようにしました

### en

- The alarm now also sounds when a break ends
- The timer now stops by itself when the break after your fourth focus session ends
- If you leave the timer running, sessions are no longer all counted as "Today" when you come back

## 提出前に確かめること

`ios-device-check` の分け方: 見た目と実機での数字は Claude、耳で聞く項目と TestFlight でのインストールは人。

| 項目 | 担当 | 状態 | 関連 |
|---|---|---|---|
| build 63 を TestFlight で入れ、iOS 27 の iPhone で起動する（提出するバイナリそのもの。手元の Xcode 26.6 のビルドでは代わりにならない） | 人（TestFlight のインストールは人の端末で行う） | 未（確かめずに提出） | #201, #228 |
| アプリを開いたまま休憩が終わったとき、アラームが約 6 秒鳴り、同時に作業の音が始まる（作業 5 分・休憩 1 分で 6 分） | 人（耳で聞く） | 未（配信後に確かめる） | #240 |
| 背面で作業の音を流したまま作業 4 回の後の休憩の終わりで止まり、「止めました」の通知が届く（作業 5 分・休憩 1 分で 24 分） | Claude（ペアリング済みの iPhone で回せるかを先に確かめる。回せなければ人） | 未（配信後に確かめる） | #224 |

## 承認後にやること

- `git tag -a v1.6.4 ef7385a` を push する（2026-12-05 済み）
- `MARKETING_VERSION` を 1.6.5 に上げる PR を出す（`release-version-bump-check`。2026-12-05 に PR #247 で merge 済み）
- 配信後に確かめる: #240（耳）・#224（背面）・#231（AdMob の app-ads.txt）。#231 は 2026-12-05 に「確認されました」を見て close。#224 は 12-05 の実機の 1 回目がテストのコードの不具合で結論なし（#224 のコメント）。その後 #240・#224 とも Simulator で確かめて 2026-12-05 に close（PO の判断。各 issue のコメント）
