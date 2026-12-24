# Git の開発ルール

このリポジトリで変更を入れるときの流れです。人もエージェントも同じルールに従います。

## ブランチと worktree

- 1つの作業に1つのブランチと worktree を使います。`main` へ直接コミットしません。
- ブランチ名は `feat/<内容>`・`fix/<内容>`・`docs/<内容>` のように種類を先頭に付けます。
- worktree は `~/.herdr/worktrees/<repo>/<branch>` に作ります。herdr-app の space から作るか、
  `herdr-wt new <branch>` を使います（[docs/herdr-wt.md](herdr-wt.md)）。同じブランチを複数の
  worktree で使い回しません。
- herdr-app が使えないときの扱いは [AGENTS.md](../AGENTS.md#herdr-の使い方) に従います。

## コミット

- メッセージは英語で、`feat:`・`fix:`・`docs:`・`test:`・`refactor:` などの種類を先頭に付けます。
- 1つのコミットには1つの目的だけを入れます。ドキュメントの整備と機能の追加は分けます。
- コミットの前に `bash -n` と `./tests/install.sh` を実行します（[AGENTS.md](../AGENTS.md)）。

## Pull Request

- タイトルと本文は日本語で書きます。本文には概要・変更内容・判断の理由・副作用・未確認の点・
  テストを書きます。関連する Issue を `Closes #<番号>` または `Refs #<番号>` で示します。
- 作成後は本文を書き換えません。追記はコメントで行います。
- CI の4環境（Ubuntu x86_64/arm64、macOS Apple Silicon/Intel）がすべて通るまで確認します。

## セルフレビュー

PR を作ったら、マージを頼む前に自分でレビューします。

1. 実装をコミットし、PR を作成します。
2. 差分を読み直し、見つけた問題を GitHub の PR に行コメントとして投稿します。
3. 指摘ごとにコミットを分けて修正します。コミットメッセージで何を直したかを明示します。
4. 各指摘のコメントに、修正したコミットを返信します。直さないと判断した指摘には理由を返信します。
5. CI が通ったことを確認してから、レビューを頼みます。

## 人の承認が要る操作

merge・rebase・ブランチや worktree の削除・`git reset`・`git clean`・force push は、
その操作ごとに人の承認を得てから行います（Codex は `.codex/rules/herdr-git.rules` で確認を求めます）。
