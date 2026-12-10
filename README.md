# My dotfiles

Vim、Neovim、shell、WezTerm、Herdrなど、再現したいユーザー設定を管理するための
dotfilesです。LinuxとmacOSへのインストールに対応しています。

## 管理方針

リポジトリの`.gitignore`はホワイトリスト方式です。管理対象のパスだけを明示し、
アプリケーションが生成する状態、キャッシュ、Telemetry ID、認証情報は追跡しません。

主な管理対象は次のとおりです。

- Bash・zsh、Vim、EditorConfig
- Neovim、WezTerm（端末エミュレーター）
- Herdr（ターミナルマルチプレクサーとworktree管理）
- Claude Codeのキー・statusline・設定の初期値と、Codex CLIの共有プロファイル
- エージェントスキルの一覧（`agent-skills.json`）
- GitHub CLIの`config.yml`（`hosts.yml`は管理しない）
- CLI のパッケージ一覧と固定バージョン（`flake.nix`・`flake.lock`）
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
herdr integration install codex
```

インストーラは以下を行います。

- 既存ファイルを`~/.dotbackup/<timestamp>/`へ退避
- 管理対象の設定だけをHOMEへsymlink
- Linuxでは`~/.local/share/fonts`、macOSでは`~/Library/Fonts`へフォントをsymlink
- vim-plugが存在しない場合は公式リポジトリからインストール
- Nix がなければ公式インストーラで導入し、gh、Go、jq、Node.js（npm・npx を含む）、
  pnpm、Marp CLI、Starship、Herdr、Neovim を専用プロファイルへ導入
- Claude Code・Codex・Antigravity CLI（`agy`）が PATH 上にない場合、それぞれの公式インストーラで導入
- Vite+（`vp`）が未導入の場合、公式インストーラで導入
- Cloudflare CLI（`cf`）を pnpm で導入し、実行するたびに npm の `latest` タグに更新
- `agent-skills.json` のエージェントスキルをユーザースコープへ導入（[エージェントスキル](#エージェントスキル)）

### Nix プロファイル

パッケージは `flake.nix` に宣言し、`flake.lock` で nixpkgs のリビジョンを固定します。
Linux x86_64 / arm64 と Apple Silicon Mac は nixpkgs 26.11、Intel Mac は
`nixpkgs-26.05-darwin` を使用します。Herdr 0.9.5 は公式リリースの実行ファイルを
環境ごとの SHA-256 で固定しています。Marp CLI 4.5.1 は Intel Mac でも使えるよう、
26.11 のレシピを 26.05 のパッケージセットでビルドします。pnpm は全環境で 12 系を指定します。

Nix が未導入の場合、systemd が動く Linux（WSL2 を含む）と Apple Silicon Mac では
NixOS 公式インストーラを `--no-confirm --no-modify-profile` で実行します。
systemd の稼働は `/run/systemd/system` で判定し、systemd がない Linux / WSL2 では
公式スクリプトのシングルユーザーモードを使います。Intel Mac では Nix 2.35.2 の
公式スクリプトを `--daemon --yes` で実行します。この版のデーモン導入は
システム全体のシェル設定を更新することがあります。初回は `/nix` の作成などに
sudo のパスワード入力を求められる場合があります。TTY なしで新規導入するには、
パスワード入力なしで sudo を実行できる環境が必要です。
HOME 内の管理対象シェル設定は `install.sh` がリンクし、既存の `~/.zshenv` や
`~/.bashrc` などは置き換える前に `~/.dotbackup/<timestamp>/` へ退避します。

`install.sh` は既定で `~/.local/state/nix/profiles/dotfiles`
（`XDG_STATE_HOME` が設定されていればその配下）に `nix profile` で導入します。
再実行するとチェックアウトの lock に合わせてプロファイルを更新します。
同じ内容なら同じ世代を使い、ビルドに失敗したときは直前のプロファイルが使えます。
既存の個人用 Nix プロファイルと共存できます。
`nix-command` と `flakes` は実行時のオプションで有効にします。
プロファイルへの追加には `nix profile add` を使い、Nix 2.29 以前では
`nix profile install` を使います。

パッケージを更新する場合は `flake.lock` を更新してから再実行します。
`--dry-run` はダウンロードや更新を行わず、`--skip-tools` は Nix 本体・プロファイルと
そのほかのオプションツール・スキルの導入を省略します。設定のリンクと vim-plug のセットアップは
`--skip-tools` でも行います。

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

### mise からの移行

1. リポジトリを更新して `./.bin/install.sh` を実行します。このチェックアウトの
   旧 `.config/mise/global.toml` を指す `~/.config/mise/config.toml` リンクは
   再実行時に外れます。個人の mise 設定、mise 本体、インストール済みツールは HOME に残ります。
2. 新しいターミナルを開き、`command -v node pnpm gh nvim` が専用プロファイルの
   `bin` を指すことを確認します。共通 PATH から mise の shims を外し、管理対象の
   Bash・zsh 設定から `mise activate` を除いています。他の起動ファイルにも
   mise の初期化を追加していた場合は、Nix を優先したいシェルでその記述を外してください。
3. 旧 Neovim の `~/.local/bin/nvim` リンクや `~/.local/opt/nvim-<platform>/` を
   整理する場合は、Nix 版の起動確認後に行ってください。旧 `--nvim-version` と
   `NVIM_VERSION`・`NVIM_ARCHIVE` の代わりに flake でバージョンを管理します。
   mise で設定されていた `GOBIN` を使っていた場合は、必要な Go コマンドを
   新しい環境で `go install` してください。共通 PATH 設定は、`GOBIN`、
   未設定なら `GOPATH/bin`、どちらも未設定なら `~/go/bin` を、ディレクトリが
   ある場合に追加します。

### そのほかのツール

Claude Code・Codex・Antigravity CLI（`agy`）は公式インストーラで `~/.local/bin` に
導入します。導入済みのコマンドは `--version` で起動を確認して再利用します。
Antigravity CLI は一時 HOME でインストールし、初回起動時に Google アカウントで
サインインします。Vite+（`vp`）は公式インストーラで `~/.local/share/vite-plus` に
導入します。Node.js とパッケージマネージャーは Nix で管理し、Vite+ 自体は
`vp upgrade` で更新します。

`cf` は専用プロファイルの Node.js と pnpm を使い、毎回 npm の `cf@latest` を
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

Bash・zsh は `~/.config/shell/path.sh` を読み込み、Nix の専用プロファイルを
`~/.local/bin` と `~/.bin` より先に追加します。pnpm のグローバルコマンド、
個人用の Nix プロファイル、Nix 本体の置き場所、Homebrew も利用できます。
`NIX_SSL_CERT_FILE` が未設定なら、実在するシステムまたは Nix プロファイルの CA 証明書を探します。
Homebrew の GNU make があれば
`make` として優先し、Docker Desktop の `~/.docker/bin` は PATH の末尾に追加します。
zsh のログインシェルは、macOS の `path_helper` や Nix デーモンの初期化後に専用プロファイルの
優先順位を戻します。非ログインシェルは `~/.zshenv` から読み込み、専用プロファイルを含む
PATH を継承した場合は、その順序を保ちます。
Bash で起動ファイルを読まず PATH も継承しないスクリプトでは、
`~/.config/shell/path.sh` を読み込んでください。

新しいターミナルを開くか、現在のシェルで次を実行して確認します。

```sh
. ~/.config/shell/path.sh
command -v nvim starship codex agy gh jq
nvim --version
```

Neovim の初回の通常起動では lazy.nvim とプラグインの取得にネット接続が必要です。
Starship は対話シェルで初期化され、`~/.config/starship.toml` の
Catppuccin Macchiato 設定を使います。WezTerm 以外の端末では、必要に応じて
同梱の FiraCode Nerd Font を選んでください。

回帰テストは `./tests/install.sh` で実行できます。GitHub Actions では macOS arm64 / Intel と
Linux x86_64 / arm64 上で固定した flake をビルドし、全コマンドの起動と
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

### Herdr

Herdr は Nix プロファイルから起動します。Herdrの設定ファイルだけを
`~/.config/herdr/config.toml`へsymlinkし、ログやセッション状態はHOME側に残します。
Codex integrationは`~/.codex/hooks.json`と`config.toml`を更新します。公式Herdr skillは
`agent-skills.json`からグローバルに導入します。

WezTermは端末エミュレーターとして引き続き使います。workspace、tab、pane、copy modeの
操作はHerdrが担当します。prefixは`Ctrl+G`で、pane分割は`d`（左右）/`r`（上下）、
移動は`h/j/k/l`、zoomは`z`、resize modeは`s`です。tab切替は`Tab`/`Shift+Tab`、
pane巡回は`Ctrl+Tab`/`Ctrl+Shift+Tab`、tab並べ替えは`Shift+[`/`Shift+]`です。

### worktreeでの作業

Herdrでworktreeを作る前に、親workspaceで意図したベースブランチ（通常は`main`）へ
移動し、最新化して作業ツリーをcleanにします。Herdrは既定で作成元のworkspaceの
`HEAD`から新しいブランチを切ります。別の基準が必要ならworktree作成時にbaseを指定します。
つまり、どのブランチをベースにするかは親workspaceの状態または明示したbaseで決まり、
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

Claude Code v2.1.275以降では、入力欄で `Enter` が改行、`Ctrl+Enter` が送信です。
WezTermは `Ctrl+Enter` をCSI-uで送ります。端末が修飾付きのEnterを区別できない
場合は、`Ctrl+X` の後に `Ctrl+S` で送信できます。
[Claude Codeのキー設定](https://code.claude.com/docs/en/keybindings)

Codex CLIでは `codex --profile dotfiles` で共有のフッター表示とキー設定を使えます。
同じ改行・送信キーを設定し、フッターはCodex標準の色付き表示を使います。項目・色・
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
残りを続行します。専用 Nix プロファイルの `npx` を使います。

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

## 管理対象の追加

新しい設定を追加するときは、次の両方へパスを明示します。

1. `.gitignore`のホワイトリスト
2. `.bin/install.sh`の`install_managed_paths`

秘密情報や再生成可能なファイルが同じディレクトリにある場合は、ディレクトリ全体では
なく必要なファイルだけを管理します。
