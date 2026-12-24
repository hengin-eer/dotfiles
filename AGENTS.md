# dotfiles リポジトリの作業ルール

## 対応環境

次のすべてで動くように変更してください。特定の環境だけで動く処理は、OS判定で分岐させます。

- WSL2（Ubuntu など。Windows 側との連携は WSL からのみ行う）
- 一般的な Linux ディストリビューション（x86_64 / arm64）
- macOS（Apple Silicon / Intel）

CI（`.github/workflows/install.yml`）は `ubuntu-24.04`・`ubuntu-24.04-arm`・`macos-15`・
`macos-15-intel` で回帰テストを実行します。GNU と BSD で挙動が違うコマンド
（`sed -i`・`readlink -f`・`date` など）や、Bash 3.2（macOS 標準）で使えない構文は避けてください。

## Herdr の使い方

このリポジトリでは、GUI の herdr-app を通常の操作画面として使います。Herdr の TUI は、普段は使わない補助手段です。
herdr-app が使えないときに人が判断して使う回避策で、エージェントが自分の判断で切り替えることはしません。

- ドキュメントや手順は herdr-app を前提に書きます。TUI の話は補助として短く添えます。
- TUI 専用の機能やキー操作を新しく足しません。既存のものは動作を保ち、削除は別の Issue で判断します。
- 作業は herdr-app の space（worktree）で行います。詳細は [README](README.md#herdr-app) を参照します。
- herdr-app が使えないときは、TUI など別の手段へ勝手に切り替えず、作業を止めて状況を人に伝えます。

## Git の開発ルール

ブランチ・コミット・PR・セルフレビューの流れは [docs/git-workflow.md](docs/git-workflow.md) に従います。

## 変更時の確認

- 管理対象を増やすときは `.gitignore` のホワイトリストと `.bin/install.sh` の
  `managed_paths` の両方に追加します。
- インストーラを変更したら `bash -n` と `./tests/install.sh` を実行し、
  必要に応じて `tests/install.sh` にテストを追加します。
- テストで macOS 標準のコマンドをコピーすると、読み取り専用の権限も引き継がれることがあります
  （`/usr/bin/jq` は 555）。上書きする前に `rm -f` してください。Linux のローカルテストでは
  気づけないので、CI の macOS の結果まで確認してください。
- 全環境共通のエージェントスキルは `agent-skills.json` で管理します（README の
  「エージェントスキル」を参照）。
