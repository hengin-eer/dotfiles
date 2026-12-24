# herdr-wt

`herdr-wt`（`.bin/herdr-wt`）は Git の worktree を作成し、herdr-app のウィンドウが
開いていれば対応する space を作成します。通常は herdr-app の端末から使います。
アプリを起動していないときや、補助手段の Herdr TUI からも使えます。

## 使い方

```bash
herdr-wt new feat/login --base main --agent codex --task 'ログイン画面を実装する'
herdr-wt ls
herdr-wt open feat/login
herdr-wt rm feat/login
```

| コマンド | 動作 |
| --- | --- |
| `new <branch>` | worktree を作成し、アプリが開いていれば space を作成する。既存ブランチはそのまま、新しいブランチは `--base`（既定は `HEAD`）から作る |
| `ls` | このリポジトリの worktree と、対応する space を一覧する |
| `open <branch>` | 対応する space を選択する。space がなければ作成し、アプリがなければパスを表示する |
| `rm <branch>` | space を閉じてから worktree を削除する。ブランチは削除しない |

`new` のオプション:

| オプション | 動作 |
| --- | --- |
| `--base REF` | 新しいブランチの起点（既定は `HEAD`） |
| `--agent CMD` | `hc run` でエージェントを起動する（`codex` は `codex --no-daemon` になる） |
| `--task TEXT` | エージェントに渡す最初の指示 |
| `--name NAME` | `hc` の端末名（既定は `wt-<slug>`） |
| `--detach` | 親端末の終了後もエージェントを動かす |
| `--no-space` | アプリの space を作成しない |

## 作成先

worktree は `<root>/<repo>/<slug>` に作成します。herdr-app や、補助手段の Herdr TUI の worktree 機能と
同じ配置です。

- `root` は既定で `~/.herdr/worktrees` です。`HERDR_WT_ROOT` で変更できます。
- `slug` はブランチ名の英数字と `._-` 以外を `-` に置き換えたものです（`feat/login` → `feat-login`）。

## 親と子のエージェント

`hc` の端末から `--agent` を付けて起動すると、子エージェントは親端末の終了時に終了します。
`--task` を付けたときは、作業が完了したときや行き詰まったときに `hc send` で親端末へ
報告するよう指示を追加します。

`--detach` を付けると、子エージェントは親端末の終了後も動作し、報告の指示は追加されません。

## worktree の削除

`herdr-wt rm` は人の確認後に実行します（Codex では承認ルールで確認を求めます）。

- メインの worktree は削除しません。
- worktree 内で `hc` の端末が動いていると削除を止めます。`--force` を付けると、この確認を省き、
  未コミットの変更があっても `git worktree remove --force` で削除します。
- `rm -rf` やブランチの削除は行いません。

## WSL

WSL では Windows 版アプリが PATH にないため、`%LOCALAPPDATA%\Programs\herdr-app\herdr-app.exe`
を探して使います。別の場所にある場合は `HERDR_APP` で指定します（空にするとアプリを使いません）。

## 注意

Claude Code は初めて開くフォルダで信頼の確認を出すため、新しい worktree では起動直後に
確認待ち（`blocked`）になります。アプリのタブか `hc attach` で応答してください。
