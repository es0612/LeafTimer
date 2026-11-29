# #231 デベロッパー URL を es0612.github.io/LeafTimer/ に変える（短い設計）

## 目的

AdMob は App Store のデベロッパー URL のドメイン直下にある `/app-ads.txt` を取りに行く。LeafTimer の URL は `https://note.com/es0612swift` で、note.com にはファイルを置けないため、app-ads.txt が「見つかりません」のままになっている（2026-11-29 に AdMob の管理画面で確認）。`https://es0612.github.io/app-ads.txt` は 2026-11-29 に公開済み（HTTP 200）なので、URL を `es0612.github.io` 配下に変えれば認証される見込み。

## 目標 / やらないこと

- 目標: `https://es0612.github.io/LeafTimer/` が HTTP 200 で、紹介とサポートの窓口を載せたページを返す
- 目標: `docs/app-store-metadata.md` の ja / en の `marketing_url` と `support_url` をこの URL にする
- 目標: ASC の 1.6.3（提出準備中）の URL 欄をこの URL にする（PO の OK を別にもらってから）
- やらないこと: プライバシーポリシーの URL の変更、ほかのアプリのページ、凝ったサイト

## 作り方（Approaches）

| 案 | 内容 | 結果 |
|---|---|---|
| A | ユーザーサイト `es0612/es0612.github.io` に `/leaftimer/` を置く | 不採用（PO 判断） |
| **B** | LeafTimer リポに履歴なしの `gh-pages` ブランチを作り、`index.html` と `.nojekyll` だけを置く。Pages の公開元は `gh-pages` の `/` | **採用（PO 判断 2026-11-29）**。ページをアプリのリポに置ける。お手伝いコインと同じ形 |
| C | ルート `es0612.github.io/` に 1 枚 | 不採用。LeafTimer 専用のサポート窓口を示しにくい |

master の `docs/` を Pages にしない（開発メモ `claude-lessons-archive.md` などが公開されるため）。

## ページの中身（PO 判断）

- 日本語と英語を 1 枚に（ASC の ja と en-US の両方の URL に使う）
- アプリ名、説明 2 行（`docs/app-store-metadata.md` の promotional_text から）、App Store へのリンク `https://apps.apple.com/app/id1520649806`
- 問い合わせ先: GitHub Issues `https://github.com/es0612/LeafTimer/issues` と note `https://note.com/es0612swift`。メールアドレスは載せない
- 見た目は `https://es0612.github.io/OtetsudaiCoin/` にならう（Claude の判断）

## 受け入れ

- PR 本文は `Refs #231`（merge では受け入れを確かめられないため）
- 1.6.3 の公開後、AdMob の app-ads.txt 画面で LeafTimer が「確認されました」になったら、根拠をコメントして #231 を手で close する（validating）
