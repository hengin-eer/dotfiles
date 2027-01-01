# My dotfiles

Vim、Neovim、shell、WezTerm、Herdrなど、再現したいユーザー設定を管理するための
dotfilesです。LinuxとmacOSへのインストールに対応しています。

## 管理方針

リポジトリの`.gitignore`はホワイトリスト方式です。管理対象のパスだけを明示し、
アプリケーションが生成する状態、キャッシュ、Telemetry ID、認証情報は追跡しません。

主な管理対象は次のとおりです。

- Bash・zsh、Vim、EditorConfig
- Neovim、WezTerm（端末エミュレーター）
- Herdr（herdr-app・herdr-core・TUIと、worktree管理の`herdr-wt`。通常はherdr-appを使います）
- Claude Codeのキー・statusline・設定の初期値と、Codex CLIの共有プロファイル
- エージェントスキルの一覧（`agent-skills.json`）
- GitHub CLIの`config.yml`（`hosts.yml`は管理しない）
- ツールの一覧とバージョン（`flake.nix`・`flake.lock`・`.config/mise/global.toml`）
- Starshipのプロンプト設定（`~/.config/starship.toml`）
- Gitの共有可能な設定
- ユーザーコマンドとフォント

`~/.config`や`~/.bin`全体はsymlinkしません。管理対象のアプリディレクトリまたは
ファイルだけを個別にsymlinkします。

## インストール

リポジトリを任意の場所へcloneし、最初にdry-runで変更内容を確認します。

```sh
git clone git@github.com:hengin-eer/dotfiles.git ~/dotfiles
cd ~/dotfiles
./.bin/install.sh --dry-run
./.bin/install.sh
. ~/.config/shell/path.sh
herdr integration install codex   # Codexの連携設定（Herdr TUIと同じ`herdr`コマンド）
```

インストーラは以下を行います。

- 既存ファイルを`~/.dotbackup/<timestamp>/`へ退避
- 管理対象の設定だけをHOMEへsymlink
- Linuxでは`~/.local/share/fonts`、macOSでは`~/Library/Fonts`へフォントをsymlink
- vim-plugが存在しない場合は公式リポジトリからインストール
- Nix がなければ公式インストーラで導入し、専用プロファイルを適用してから `mise install` を実行
- Claude Code・Codex・Antigravity CLI（`agy`）が PATH 上にない場合、それぞれの公式インストーラで導入
- Vite+（`vp`）が未導入の場合、公式インストーラで導入
- Cloudflare CLI（`cf`）を pnpm で導入し、実行するたびに npm の `latest` タグに更新
- `agent-skills.json` のエージェントスキルをユーザースコープへ導入（[エージェントスキル](#エージェントスキル)）
- `--with-herdr-core` を付けたときだけ、herdr-core（`hc`）を公式インストーラで導入（[herdr-core](#herdr-core)）
- `--with-herdr-app` を付けたときだけ、GUI の herdr-app を導入して `settings.json` をマージ（[herdr-app](#herdr-app)）
- `--with-wsl-mtu` を付けたときだけ、WSL の MTU を Tailscale 向けに引き上げる systemd サービスを導入（`sudo` が必要。[詳細](docs/herdr-remote.md#ssh-が途中で止まるとき)）

### Nix と mise

- **Nix** は gh、jq、Starship、Herdr TUI（`herdr`コマンド）、Neovim、mise 本体、delta を管理します。
  `flake.lock` は Linux と Apple Silicon Mac に nixpkgs 26.11、Intel Mac に
  `nixpkgs-26.05-darwin` を指定しています。Herdr TUI は公式配布の SHA-256 を固定しています。
- **mise** は Go、Node.js、npm、pnpm、Marp CLI を管理します。
  `.config/mise/global.toml` を `~/.config/mise/config.toml` にリンクします。
  npm は Node.js 同梱版より先に選ばれるようにします。pnpm と Marp CLI は Intel Mac でも
  同じ版を使えるよう npm バックエンドを指定します。Go は `latest` を解決します。

専用プロファイルは `${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/dotfiles` に作成します。
再実行で lock に合わせて更新し、以前の世代はロールバックに使えます。
Nix の experimental features は実行時だけ有効にします。
mise の shim は専用プロファイルの mise を指すよう再生成します。
`mise install` に失敗した場合は、原因を表示してセットアップを停止します。
mise 本体は Nix で更新するため、`mise self-update` は使いません。以前 mise で導入した
gh・jq・Starship・Herdr TUI は不要になるので、`mise ls` で版を確認して `mise uninstall` で削除できます。

Nix の新規導入は systemd が動く Linux / WSL2 と Apple Silicon Mac でデーモン構成、
systemd がない Linux / WSL2 でシングルユーザー構成を使います。Intel Mac は Nix 2.35.2 の
デーモン構成を使い、公式スクリプトがシステム全体のシェル設定を更新することがあります。
デーモン導入の確認は省略します。TTY なしで新規導入するにはパスワードなしで sudo が必要です。
既存の `~/.zshenv`、`~/.bashrc`、
mise の設定などはリンク前に `~/.dotbackup/<timestamp>/` へ退避します。

更新するツールに応じて `flake.lock` または mise の設定を更新してから再実行します。
`--dry-run` は変更の予定を表示します。`--skip-tools` はパッケージとスキルの導入を省略し、
設定のリンクと vim-plug のセットアップを行います。

```sh
nix --extra-experimental-features 'nix-command flakes' flake update
./.bin/install.sh
```

古い世代を整理する場合は、削除対象を確認してから実行します。削除した世代には戻せなくなります。

```sh
profile="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/dotfiles"
nix --extra-experimental-features nix-command profile wipe-history --profile "$profile" --older-than 30d --dry-run
nix --extra-experimental-features nix-command profile wipe-history --profile "$profile" --older-than 30d
```

### そのほかのツール

Claude Code・Codex・Antigravity CLI（`agy`）は公式インストーラで `~/.local/bin` に
導入します。導入済みのコマンドは `--version` で起動を確認して再利用します。
Antigravity CLI は一時 HOME でインストールし、初回起動時に Google アカウントで
サインインします。Vite+（`vp`）は公式インストーラで `~/.local/share/vite-plus` に
導入します。Node.js とパッケージマネージャーは mise で管理し、Vite+ 自体は
`vp upgrade` で更新します。

`cf` は mise 管理の Node.js と pnpm を使い、毎回 npm の `cf@latest` を
導入します。公開後の待機時間（`minimumReleaseAge`）から `cf` 本体だけを除外します。
導入や起動確認に失敗した場合は警告を出し、残りのセットアップを続けます。
コマンドの配置先は `$PNPM_HOME/bin` で、`PNPM_HOME` の既定値は
`~/.local/share/pnpm` です。

公式インストーラは一時ディレクトリに保存し、ダウンロードが完了してから実行します。
新規導入時は `CLAUDE_CODE_RELEASE`（既定は `stable`）、`CODEX_RELEASE`、
`VP_VERSION` でバージョンを指定できます。

### GitHub CLI（gh）

認証情報（`~/.config/gh/hosts.yml`）は管理対象外なので、初回だけ手動でログインします。
未ログインの場合はインストーラの最後にも案内を表示します。

```sh
gh auth login   # ブラウザまたはトークンで GitHub にログイン
```

git の通信は SSH を前提とし、`.config/gh/config.yml` の `git_protocol` も `ssh` にしています。
そのため `gh repo clone` や `gh pr checkout` も SSH の remote を使い、git の
credential helper の設定は不要です。

HTTPS の remote を使う場合は、`GH_PATH=gh gh auth setup-git` で credential helper を
設定すると、プロファイルを更新しても PATH から `gh` を解決できます。
インストーラは `~/.gitconfig` に mise 配下の `gh` を指す helper があれば警告します。
既存の helper は同じコマンドで更新できます。

### シェルの PATH と起動確認

Bash・zsh の共通 PATH は、Nix の専用プロファイル、mise の shims、`~/.local/bin` と
`~/.bin` の順に並べます。対話シェルでは `mise activate` が有効になり、非対話シェルでは
shims 経由でツールを使えます。新しい mise が shims を
Nix より前へ移動しないよう、`MISE_ACTIVATE_SHIMS=false` を指定します。zsh のログイン時は macOS のシステム設定後にこの優先順位を戻し、
非ログイン時は設定済みの PATH の順序を保ちます。

Bash で起動ファイルを読まず PATH も継承しないスクリプトでは、
`~/.config/shell/path.sh` を読み込んでください。

新しいターミナルを開くか、現在のシェルで次を実行して確認します。

```sh
. ~/.config/shell/path.sh
command -v mise gh jq nvim delta node npm pnpm go marp
nvim --version
```

Neovim の初回の通常起動では lazy.nvim とプラグインの取得にネット接続が必要です。
Starship は対話シェルで初期化され、`~/.config/starship.toml` の
Catppuccin Macchiato 設定を使います。WezTerm 以外の端末では、必要に応じて
同梱の FiraCode Nerd Font を選んでください。

回帰テストは `./tests/install.sh` で実行できます。GitHub Actions では macOS arm64 / Intel と
Linux x86_64 / arm64 上で flake をビルドし、Nix のコマンドの起動、mise のツールのバージョンと
Neovim の API・runtime を確認します。

### WSL から Windows へ WezTerm 設定をコピー

WSL で `install.sh` を実行すると、完了時にコピーコマンドが案内されます。WSL のシェルで
次を実行し、コピー元とコピー先を確認してください。コピー先の既定値は Windows の
`%USERPROFILE%/.config/wezterm` で、プロファイルの取得には `cmd.exe` と `wslpath` を使います。

```sh
~/.bin/wezterm-sync-windows --dry-run
~/.bin/wezterm-sync-windows
```

インストール前はリポジトリ内で `./.bin/wezterm-sync-windows` を実行できます。
プロファイルを取得できない場合は、`--dest` にコピー先の WezTerm ディレクトリを WSL の
パスで指定します。確認を省略する場合は `--yes` を付けます。

```sh
~/.bin/wezterm-sync-windows --dest '/mnt/c/Users/Your Name/.config/wezterm' --yes
```

リポジトリの `.config/wezterm` から差分のあるファイルをコピーします。コピー先にだけ
あるファイルは残り、差分がなければ変更はありません。既存の設定がある場合は変更前に
WSL の `~/.dotbackup/<timestamp>/.config/wezterm` へコピー先全体をバックアップします。
コピー対象のパスで symlink やファイルとディレクトリの衝突が見つかると停止します。
設定が使用する FiraCode Nerd Font は Windows 側にインストールしてください。

### Mac の WezTerm

WezTerm 本体の導入は dotfiles のインストーラとは別に行います。
Homebrew が使える場合は、[WezTerm 公式の macOS 手順](https://wezterm.org/install/macos.html)
に従って次を実行します。導入済みの場合は本体の再インストールは不要です。

```sh
brew install --cask wezterm
./.bin/install.sh
wezterm show-keys
wezterm ls-fonts
open -a WezTerm
```

`~/.config/wezterm/wezterm.lua` を読み込み、Mac ではユーザーのログインシェルを起動します。
`WSL:Ubuntu` と Acrylic は Windows でだけ設定します。Mac では背景の blur を有効にし、
インストーラが配置する `~/Library/Fonts` を `font_dirs` に追加して
FiraCode Nerd Font を検索します。CoreText が symlink 先のフォントを認識しない場合も
WezTerm が直接読み込みます。`wezterm ls-fonts` で FiraCode Nerd Font が表示されることを
確認してください。フォント検索の仕様は [公式 font_dirs ドキュメント](https://wezterm.org/config/lua/config/font_dirs.html)
を参照してください。

コピーと貼り付けは Mac 標準の `Cmd+C` / `Cmd+V` を使えます。
WezTerm のログインシェルで共通の PATH 設定が読み込まれるため、
セットアップ済みの `nvim` や `claude` をそのまま実行できます。

### Herdr の構成

Herdr は次の3つで構成され、使い方が異なります。このリポジトリでは herdr-app を通常使います。

| 名前 | 役割 | 位置づけ |
| --- | --- | --- |
| [herdr-app](#herdr-app) | space・tab・pane で端末を表示する GUI | 通常はこれを使う |
| [herdr-core](#herdr-core)（`hc`） | app が接続する、閉じても動き続ける端末の実行環境 | app の接続先として入れる |
| [Herdr TUI](#herdr-tui)（`herdr`） | 端末の中で動くマルチプレクサー | 普段は使わない補助手段 |

### herdr-app

herdr-app は herdr-core の端末を space・tab・pane で表示する GUI アプリで、このリポジトリで
通常使う画面です。Herdr（TUI）とは別に動くので、TUI を併用しても干渉しません。導入は opt-in です。

```sh
./.bin/install.sh --with-herdr-core --with-herdr-app
```

- **WSL**: Windows 版アプリを入れます。WSL から `powershell.exe` で公式の `install.ps1` を実行し、
  `%LOCALAPPDATA%\Programs\herdr-app` に展開します。設定は Windows 側の
  `%USERPROFILE%\.config\herdr-app\settings.json` にマージし、`wsl` に今のディストリビューション
  （`$WSL_DISTRO_NAME`）を入れます。これでアプリは WSL モードで起動し、端末とファイルは WSL 側で動きます。
  core は WSL の中に要ります。`--with-herdr-core` を付けるか、アプリの Setup で導入してください
- **macOS・Linux**: 公式の `install.sh` で入れます（core がなければ一緒に入ります）。Intel Mac 向けの
  ビルドはないため、警告を出して飛ばします。設定は `~/.config/herdr-app/settings.json` にマージします
- **settings.json**: Claude Code と同じく、リポジトリの `.config/herdr-app/settings.json` を既定値にし、
  既存の個人設定を優先してマージします。既定値は worktree の置き場所（`~/.herdr/worktrees`）だけです。
  書き換える前のファイルは `~/.dotbackup/` に退避します
- アプリと core の更新はアプリに任せます。版は固定しません。`--skip-tools` では導入を飛ばし、
  設定のマージだけを行います

`keys.json` は管理しません。一度でも編集すると、アプリの更新で新しい既定キーが入らなくなるためです。
キーマップ・mods・layouts の同期は別の Issue で扱います。

laptop の app から desktop の core につなぎ、同じ space で作業する手順は
[docs/herdr-remote.md](docs/herdr-remote.md) にまとめています。

### herdr-core

herdr-core（`hc`）は、エージェントやプログラムを閉じても動き続ける端末で実行します。
通常使う GUI の herdr-app は、この core に接続して画面を出します。Herdr（TUI）とは別のサーバーなので、
TUI を併用しても干渉しません。

導入は opt-in です。`./.bin/install.sh --with-herdr-core` を実行すると、`hc` が PATH 上に
なければ公式インストーラ（`https://releases.herdr.dev/core/install.sh`）で
`~/.local/bin/herdr-core` と `hc` を入れます。GitHub Releases がないため mise では版を
固定できません。導入後の更新は herdr-app と `hc update` に任せ、版は固定しません。
`--skip-tools` と同時に指定した場合は導入しません。herdr-app を Windows（WSL モード）や
macOS に入れると、core も app のセットアップで入ります。

設定は次の2つを symlink します。オプションを付けなくてもリンクだけは作ります。

- `~/.config/herdr-core/config.toml`: `restore_screen` などの設定
- `~/.config/herdr-core/templates/`: `hc run <名前> "<タスク>"` で起動するエージェントの役割。
  `reviewer`（Codex、読み取り専用のレビュー）と `implementer`（Claude Code、実装）を置いています

Codex を hc から起動するときは `codex --no-daemon` にします。付けないと、Codex の実行する
コマンドが hc の端末の外で動きます。Claude Code は初めて開くフォルダで信頼の確認を求めるので、
起動直後は `blocked` になります。

### worktreeでの作業

herdr-appでworktreeを作る前に、親のspaceで意図したベースブランチ（通常は`main`）へ
移動し、最新化して作業ツリーをcleanにします。既定では作成元のspaceの
`HEAD`から新しいブランチを切ります。別の基準が必要ならworktree作成時にbaseを指定します。
つまり、どのブランチをベースにするかは親spaceの状態または明示したbaseで決まり、
常に自動で`main`になるわけではありません。

各worktreeは独立した作業ディレクトリとindexを持つため、そこで通常のCLIやGitコマンドを
実行できます。一方、Gitのブランチ情報やオブジェクトは共有されます。同じブランチを複数の
worktreeで同時にcheckoutすることはできず、branch/refを書き換える操作も他worktreeへ
影響し得ます。複数の作業で同一ブランチを使い回さないでください。

エージェントはworktree内で実装、確認、commit、push、PR作成まで進めます。merge、rebase、
ブランチ削除、worktree削除、reset、clean、force-pushは人の確認後に行います。Codex向けの
コマンド承認ルールは`.codex/rules/herdr-git.rules`で管理し、既存の`default.rules`は変更
しません。自然言語の共通指示は`.codex/AGENTS.md`から`~/.codex/AGENTS.md`へsymlink
します。

#### herdr-wt

`herdr-wt`はworktreeの作成・削除と、herdr-appのspaceの作成・選択・終了をまとめて行います。
`--agent`を付けると、作成したworktreeでエージェントも起動します。アプリを起動していないときも
使えます。使い方は[docs/herdr-wt.md](docs/herdr-wt.md)を参照してください。

### Herdr TUI

> [!NOTE]
> 通常は GUI の herdr-app を使います（[herdr-app](#herdr-app)）。このセクションの TUI は
> 普段は使わない補助手段です。扱いの方針は [AGENTS.md](AGENTS.md#herdr-の使い方) を参照してください。

Herdr TUI（`herdr` コマンド）は Nix プロファイルから起動します。Herdr TUIの設定ファイルだけを
`~/.config/herdr/config.toml`へsymlinkし、ログやセッション状態はHOME側に残します。
Codex integrationは`~/.codex/hooks.json`と`config.toml`を更新します。公式Herdr skill（TUIを操作するスキル）は
`agent-skills.json`からグローバルに導入します。

WezTermは端末エミュレーターとして引き続き使います。workspace、tab、pane、copy modeの
操作はHerdr TUIが担当します。prefixは`Ctrl+G`で、pane分割は`d`（左右）/`r`（上下）、
移動は`h/j/k/l`、zoomは`z`、resize modeは`s`です。tab切替は`Tab`/`Shift+Tab`、
pane巡回は`Ctrl+Tab`/`Ctrl+Shift+Tab`、tab並べ替えは`Shift+[`/`Shift+]`です。

### Claude Code・Codex CLIの設定

Claude Codeの `keybindings.json` と `statusline.sh` を `~/.claude/` にファイル単位で
symlinkします。`~/.claude/settings.json` は実ファイルとして配置します。既存の設定が
ある場合は `jq` で読み込み、言語やテーマ、モデルなどの個人設定を優先しながら
共有のstatuslineを反映します。更新前の設定は `~/.dotbackup/` に退避します。
`/model` や `/voice` で保存した設定はHOME側に残ります。

statuslineはペイン幅に合わせて折り返します。コンテキストと5時間・週間枠の使用率、
セッションの入出力トークン数と推定コストを、Claude Codeから値が渡されたときに表示します。
`jq` は既存設定のマージ前に導入します。`--skip-tools` を指定した場合は PATH 上の jq を使います。
jq が起動できない状態では警告を出して既存設定を保持し、statusline には `Status: install jq` を表示します。

Claude CodeとCodex CLIでは、標準の `Enter` で送信し、`Ctrl+J` で改行できます。
[Claude Codeのキー設定](https://code.claude.com/docs/en/keybindings)

Codex CLIでは `codex --profile dotfiles` で共有のフッター表示を使えます。
フッターはCodex標準の色付き表示を使い、項目・色・
表示幅はCodex側の描画に従い、Claude Codeと同じ複数行や色のしきい値は設定できません。
`~/.codex/config.toml` のtrust設定などはCodexが管理します。
`~/.codex/dotfiles.config.toml` は実ファイルとして配置し、再インストール時に差分が
あればバックアップしてリポジトリの内容を反映します。
[Codex CLIの設定レイヤー](https://learn.chatgpt.com/docs/config-file/config-basic)

#### WSL2で音声入力を使う

WSL2とWSLgを使い、Windowsの設定でデスクトップアプリのマイクへのアクセスを許可します。
Ubuntu/Debianで必要なパッケージは次のコマンドで導入します。インストーラはWSLで
案内を表示し、パッケージ導入は手動で行います。

```sh
sudo apt install pulseaudio-utils sox libsox-fmt-pulse libasound2-plugins
pactl list short sources
```

WSLgのソケットがあり `PULSE_SERVER` が未設定なら、共通のシェル設定が
`unix:/mnt/wslg/PulseServer` を補います。録音ソースを確認後、Claude Codeに
Claude.aiアカウントでサインインして `/voice hold` を実行します。
対応するCodex CLIビルドでは `/voice` または `F8` で音声会話を開始できます。
CodexはALSA経由で録音・再生するため、WSLgに接続するPulseAudioプラグインと
ALSAのデフォルトデバイス設定が必要です。既存のALSA設定は各環境で管理します。
[Claude Codeの音声入力](https://code.claude.com/docs/en/voice-dictation)、
[Codex CLIの音声会話](https://learn.chatgpt.com/docs/developer-commands?surface=cli)

### Claude Code と Neovim の連携

Claude Code CLI は `./.bin/install.sh` が
[公式のネイティブインストーラ](https://code.claude.com/docs/en/setup)で導入します。

```sh
. ~/.config/shell/path.sh
claude --version
claude
```

初回は自分のアカウントでブラウザ認証を完了してください。認証情報は dotfiles に保存しません。
ネイティブ版は自動更新され、`~/.local/bin/claude` は共通 PATH 設定で読み込まれます。

Neovim は [claudecode.nvim](https://github.com/coder/claudecode.nvim) と snacks.nvim を
lazy.nvim で導入します。初回起動の取得を待つか、次でプラグインをインストールします。

```sh
nvim --headless '+Lazy! install' '+qa!'
nvim
```

プラグインのバージョンは固定せず、新しい環境では最新を取得します。lazy.nvim が作る
`lazy-lock.json` は環境ごとの記録なので、管理対象にしません。特定の版に固定したい
プラグインは、`.config/nvim/lua/plugins/` の指定に `commit` か `tag` を書きます。

`:ClaudeCode` または `Space a c` で Claude Code を開きます。
`Space a f` でフォーカス、`Space a b` で現在のファイル追加、ビジュアル選択後の
`Space a s` で選択範囲の送信、`Space a a` / `Space a d` で変更の採用 / 却下を行います。
CLI が見つからない場合は新しいターミナルを開き、`command -v claude` を確認してください。

## エージェントスキル

全環境で共通に使うスキルは`agent-skills.json`に列挙し、インストーラが
[skills CLI](https://github.com/vercel-labs/skills)（`npx skills`）でユーザースコープへ導入します。
スキル本体はdotfilesに複製しません。

```json
{
  "agents": ["claude-code", "codex", "opencode", "antigravity"],
  "sources": [
    { "source": "herdrdev/herdr", "skills": ["herdr"] },
    { "source": "owner/repo", "ref": "v1.2.0", "skills": ["pinned-skill"] }
  ]
}
```

- `agents`: 導入先のエージェント。値は`npx skills add --help`の`--agent`と同じです
  （OpenCodeとCodexは`~/.agents/skills`を共有するため追加の設定は不要です）。
- `sources`: GitHubの`owner/repo`（またはURL）と、そこから導入するスキル名。
- `ref`（任意）: タグまたはコミットで固定します。省略すると導入のたびに最新を取得します。

実体は`~/.agents/skills/<name>`に置かれ、Codex・OpenCodeはそこを直接読みます。
Claude Codeには`~/.claude/skills/<name>`、Antigravityには`~/.gemini/config/skills/<name>`から
symlinkが張られます。
導入結果は`~/.agents/.skill-lock.json`に記録されますが、skills CLIはこのファイルから
ユーザースコープのスキルを復元できない
（[vercel-labs/skills#683](https://github.com/vercel-labs/skills/issues/683)）ため、
dotfilesでは`agent-skills.json`を正とします。

スキルの追加・削除は`agent-skills.json`を編集してPRで反映します。インストーラを再実行すると
最新版に更新されます。一覧から外したスキルは自動では消えないため、
`npx skills remove -g <name>`で削除してください。導入に失敗したソースは警告を出して
残りを続行します。mise の `npx` を使います。

旧`codex-personal-skills`のPython installerで作ったsymlinkが`~/.agents/skills`に残っている場合は、
先に削除してからインストーラを実行してください。

Windowsデスクトップ版をWSLエージェントで使う場合も、WSL側で実行します。反映されない
場合はデスクトップ版を再起動して新しいチャットを開始してください。

### 旧構成からの移行

`~/.config`または`~/.bin`がこのリポジトリへのsymlinkの場合、インストーラは
未管理の設定をHOME側の実ディレクトリへ移してから、管理対象だけをlinkし直します。
別の場所を指すsymlinkは安全のため変更せず、エラー終了します。

Gitの氏名・メールはローカルの`~/.gitconfig`に残ります。共有可能な設定だけを
`~/.gitconfig_shared`から読み込みます。GitHub CLIの認証情報を含む
`~/.config/gh/hosts.yml`もローカルに残ります。

`git diff`・`log`・`show`・`grep`と`git add -p`は[delta](https://github.com/dandavison/delta)で表示し、行内の
変更箇所を強調します。行頭の`+`・`-`は残し、日本語のように空白で区切らない文は1文字単位で比較します。delta がない環境（`--skip-tools`など）では Git 標準に近い表示（ページャーは`less`）になります。

対応する Git（2.35 以上）では、インストーラが`~/.gitconfig`に
`merge.conflictStyle = zdiff3`を設定し、コンフリクトに共通の祖先を残します。すでに指定がある
場合は変更しません。

### delta の設定を試す

`delta-lab` は、サンプルのリポジトリを作り、隔離した`HOME`でシェルを開きます。実際の
`~/.gitconfig`は読み書きしません。設定はスクリプトと同じ場所の`.gitconfig_shared`から読むため、
マージ前のブランチも worktree で試せます。

```sh
./.bin/delta-lab                  # 隔離したシェルに入る（exit で終了）
./.bin/delta-lab run default show # 1回だけ実行する
```

シェルでは`use <プリセット>`で見た目を切り替え、`use`だけで既定に戻します。
| プリセット | 内容 |
| --- | --- |
| `lab-lines` | 行番号と構文ハイライト |
| `lab-split` | 左右に並べて表示。幅の広い端末向け |
| `lab-grep` | `git grep`の結果をファイル名の見出しでまとめる |
| `lab-nav` | `n`/`N`で移動、ファイル名と行番号をリンク化 |

先頭に`+`を付けると既定の配色に追加し、付けないと置き換えます。シェルの外では
`DELTA_FEATURES=lab-lines git show`のように指定します（`.gitconfig_shared`の反映後）。

使い続けたい設定は`~/.gitconfig`に書きます。`[delta]`セクションが`include`より前にあると
共有設定に上書きされるため、`include`より後に置いてください。

```ini
[delta]
	features = diff-highlight lab-nav
```

`delta`が未導入の場合は、Nix で`flake.lock`の版を作業用にビルドします（profile は変更しません）。

## 管理対象の追加

新しい設定を追加するときは、次の両方へパスを明示します。

1. `.gitignore`のホワイトリスト
2. `.bin/install.sh`の`install_managed_paths`

秘密情報や再生成可能なファイルが同じディレクトリにある場合は、ディレクトリ全体では
なく必要なファイルだけを管理します。
