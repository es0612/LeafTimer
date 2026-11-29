# #231 デベロッパー URL の変更 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `https://es0612.github.io/LeafTimer/` に紹介とサポートのページを公開し、`docs/app-store-metadata.md` の URL をそこへ向ける。

**Architecture:** LeafTimer リポに履歴なしの `gh-pages` ブランチ（`index.html` と `.nojekyll` のみ）を作り、GitHub Pages の公開元にする。master 側はメタデータの文書だけを直す。ASC への書き込みはこの plan に含めない（PR 作成後、PO の OK を別にもらってコントローラが行う）。

**Tech Stack:** 手書きの HTML 1 枚（外部の CSS / JS / フォントなし）、GitHub Pages（legacy build・branch `gh-pages` / path `/`）、`gh` CLI

**Spec:** `docs/superpowers/specs/2026-11-29-issue-231-developer-url.md`

## Global Constraints

- 公開 URL: `https://es0612.github.io/LeafTimer/`（末尾スラッシュ付き。大文字小文字もこのとおり）
- App Store のリンク: `https://apps.apple.com/app/id1520649806`
- 問い合わせ先: `https://github.com/es0612/LeafTimer/issues` と `https://note.com/es0612swift`。メールアドレスは載せない
- master の `docs/` を Pages の公開元にしない
- PR 本文は `Refs #231`（`Closes` / `Fixes` は使わない）
- 既定ブランチは `master`

## Review Focus

1. 末尾スラッシュなしの `https://es0612.github.io/LeafTimer` → 301 で `/LeafTimer/` に移り、最終的に 200（Task 1 Step 5 で確認）
2. ダークモードの端末で開いても文字が読める（`prefers-color-scheme: dark` で背景と文字の色を両方変える。Task 1 Step 1 の条件）
3. iPhone の幅（375px）で横スクロールが出ない（viewport meta と `max-width`。Task 1 Step 1 の条件）
4. Jekyll が `index.html` 以外を加工・除外しない（`.nojekyll` がある。Task 1 Step 5 で確認）
5. ユーザーサイトの `https://es0612.github.io/app-ads.txt` が、Pages を足した後も 200 のまま（Task 1 Step 5 で確認）

---

### Task 1: gh-pages ブランチに紹介ページを公開する

**Files:**
- Create（`gh-pages` ブランチ）: `index.html`, `.nojekyll`

**Interfaces:**
- Produces: `https://es0612.github.io/LeafTimer/` が 200（Task 2 がこの URL を文書に書く）

- [ ] **Step 1: 履歴なしのブランチを worktree で作る**（master の作業ツリーを動かさない）

```bash
cd /Users/shinya/workspace/claude/LeafTimer && git worktree add --detach /private/tmp/claude-501/leaftimer-gh-pages && cd /private/tmp/claude-501/leaftimer-gh-pages && git switch --orphan gh-pages
```

Expected: `git -C /private/tmp/claude-501/leaftimer-gh-pages status --short` が空、`git log` が "does not have any commits yet"。

`index.html` の条件（中身は implementer が書く）:
- `<html lang="ja">`、`<meta name="viewport" content="width=device-width, initial-scale=1">`、`<title>LeafTimer</title>`
- 日本語の節と英語の節（`lang="en"`）。それぞれにアプリ名、説明 2 行（`docs/app-store-metadata.md` の ja / en の promotional_text を短くしたもの）、App Store へのリンク、「お問い合わせ / Support」として GitHub Issues と note のリンク
- CSS はインライン。`:root` に色の変数、`@media (prefers-color-scheme: dark)` で同じ変数を上書き。本文は `max-width: 40rem`
- 見た目は `https://es0612.github.io/OtetsudaiCoin/` を `curl -s` で読んで、構成をならう（色は葉の緑系）

- [ ] **Step 2: 中身の確認**

Run: `cd /private/tmp/claude-501/leaftimer-gh-pages && for p in 'apps.apple.com/app/id1520649806' 'github.com/es0612/LeafTimer/issues' 'note.com/es0612swift' 'prefers-color-scheme: dark' 'name="viewport"'; do printf '%s: ' "$p"; /usr/bin/grep -c "$p" index.html; done; /usr/bin/grep -cE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[a-z]{2,}' index.html`
Expected: 上の 5 行がすべて 1 以上、最後（メールアドレス）が 0

- [ ] **Step 3: commit と push**

```bash
cd /private/tmp/claude-501/leaftimer-gh-pages && touch .nojekyll && git add index.html .nojekyll && git commit -m "docs: LeafTimer の紹介とサポートのページ (#231)" && git push -u origin gh-pages
```

- [ ] **Step 4: Pages を有効にする**

Run: `gh api -X POST repos/es0612/LeafTimer/pages -f 'source[branch]=gh-pages' -f 'source[path]=/' -q '.html_url'`
Expected: `https://es0612.github.io/LeafTimer/`

- [ ] **Step 5: 公開を確かめる**（ビルドに数分かかる。`until` で 200 を待つ）

Run: `until [ "$(curl -s -o /dev/null -w '%{http_code}' https://es0612.github.io/LeafTimer/)" = 200 ]; do sleep 15; done; curl -sL -o /dev/null -w '%{http_code} %{url_effective}\n' https://es0612.github.io/LeafTimer; curl -s -o /dev/null -w 'nojekyll %{http_code}\n' https://es0612.github.io/LeafTimer/.nojekyll; curl -s -o /dev/null -w 'app-ads %{http_code}\n' https://es0612.github.io/app-ads.txt; curl -s https://es0612.github.io/LeafTimer/ | /usr/bin/grep -c 'github.com/es0612/LeafTimer/issues'`
Expected: `200 https://es0612.github.io/LeafTimer/`、`nojekyll 200`、`app-ads 200`、最後が 1 以上

- [ ] **Step 6: worktree を片付ける**

Run: `cd /Users/shinya/workspace/claude/LeafTimer && git worktree remove /private/tmp/claude-501/leaftimer-gh-pages && git worktree list`
Expected: 一覧に `leaftimer-gh-pages` がない

### Task 2: メタデータの URL を直して PR を作る

**Files:**
- Modify: `docs/app-store-metadata.md:10`（ja の `marketing_url`）、ja の節に `- support_url:` を 1 行足す、`:78`（en の support_url）、`:82`（en の marketing_url）
- Move: plan と spec を `docs/superpowers/plans/archive/` と `docs/superpowers/specs/archive/` へ

**Interfaces:**
- Consumes: Task 1 の URL `https://es0612.github.io/LeafTimer/`

- [ ] **Step 1: 直す前の数を確かめる**

Run: `/usr/bin/grep -c 'note.com/es0612swift' docs/app-store-metadata.md`
Expected: `3`

- [ ] **Step 2: 4 か所を `https://es0612.github.io/LeafTimer/` にする**（ja は `- marketing_url:` の次の行に `- support_url: https://es0612.github.io/LeafTimer/` を足す）

- [ ] **Step 3: 直した後の数を確かめる**

Run: `/usr/bin/grep -c 'note.com/es0612swift' docs/app-store-metadata.md; /usr/bin/grep -c 'https://es0612.github.io/LeafTimer/' docs/app-store-metadata.md; git diff --stat`
Expected: `0`、`4`、変更は `docs/app-store-metadata.md` の 1 ファイルだけ

- [ ] **Step 4: commit**

```bash
git add docs/app-store-metadata.md && git commit -m "docs: マーケティング URL とサポート URL を es0612.github.io/LeafTimer/ にする (#231)"
```

- [ ] **Step 5: plan と spec を archive へ移し、検査を通す**

Run: `git mv docs/superpowers/plans/2026-11-29-issue-231-developer-url.md docs/superpowers/plans/archive/ && git mv docs/superpowers/specs/2026-11-29-issue-231-developer-url.md docs/superpowers/specs/archive/ && cd /Users/shinya/workspace/claude/LeafTimer/app && make plan-docs-check claude-md-size-check`
Expected: 出力に `Running plan-docs-check...` と `Running claude-md-size-check...` があり、`Error` と `No rule to make target` がない

```bash
cd /Users/shinya/workspace/claude/LeafTimer && git commit -m "docs: #231 の plan と spec を archive へ移す"
```

- [ ] **Step 6: push と PR**（`git fetch && gh pr list --state all --head fix/issue-231-developer-url` で既存の PR がないことを先に確かめる）

PR タイトル: `docs: デベロッパー URL を es0612.github.io/LeafTimer/ にする (#231)`。本文に、公開したページの URL、Task 1 Step 5 の確認結果、`Refs #231`、「ASC の 1.6.3 の URL は PO の OK 後にコントローラが変える」を書く。
