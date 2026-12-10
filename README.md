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
- miseのツールバージョン設定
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
mise install
herdr integration install codex
```

インストーラは以下を行います。

- 既存ファイルを`~/.dotbackup/<timestamp>/`へ退避
- 管理対象の設定だけをHOMEへsymlink
- Linuxでは`~/.local/share/fonts`、macOSでは`~/Library/Fonts`へフォントをsymlink
- vim-plugが存在しない場合は公式リポジトリからインストール
- `nvim` が PATH 上にない場合、固定バージョンの公式配布を取得・検証して
  `~/.local/opt/nvim-<platform>/` に配置し、`~/.local/bin/nvim` を symlink
- mise・Claude Code・Codex・Antigravity CLI（`agy`）が PATH 上にない場合、それぞれの公式インストーラで導入
- GitHub CLI（gh）を mise で導入（mise 以外の gh が PATH 上にあれば再利用）
- jq を mise で導入（起動できる `jq` が PATH 上にあれば再利用）
- Starship を mise で導入（起動できる `starship` が PATH 上にあれば再利用）
- 最新版の Go を mise で導入（mise 以外の `go` が PATH 上にあれば再利用）
- Vite+（`vp`）が未導入の場合、公式インストーラで導入
- Cloudflare CLI（`cf`）を pnpm で導入し、実行するたびに npm の `latest` タグに更新
- `agent-skills.json` のエージェントスキルをユーザースコープへ導入（[エージェントスキル](#エージェントスキル)）

### ツールの導入（mise・gh・jq・Starship・Go・Vite+・cf・Claude Code・Codex・Antigravity CLI）

各ツールの導入処理は `.bin/install.d/` に分割し、`install.sh` から読み込みます。

| ファイル | 内容 |
| --- | --- |
| `tools.sh` | 共通処理（取得・実行・後片付け・起動確認） |
| `mise.sh` | [mise 公式インストーラ](https://mise.jdx.dev/installing-mise.html)（`https://mise.run`） |
| `gh.sh` | `mise install gh`（バージョンは `.config/mise/global.toml` で固定） |
| `jq.sh` | `mise install jq`（バージョンは `.config/mise/global.toml` で固定） |
| `starship.sh` | `mise install starship`（バージョンは `.config/mise/global.toml` で固定） |
| `go.sh` | `mise install go`（`.config/mise/global.toml` で `latest` を指定） |
| `vite-plus.sh` | [Vite+ 公式インストーラ](https://viteplus.dev/guide/)（`https://vite.plus`） |
| `cf.sh` | mise 管理の Node.js と pnpm で、npm の `latest` タグが指すバージョンをグローバルに導入 |
| `claude.sh` | [Claude Code ネイティブインストーラ](https://code.claude.com/docs/en/setup)（`stable` チャネル） |
| `codex.sh` | Codex CLI 公式 standalone インストーラ（`https://chatgpt.com/codex/install.sh`） |
| `antigravity.sh` | [Antigravity CLI 公式インストーラ](https://antigravity.google/docs/install)（`https://antigravity.google/cli/install.sh`） |
| `skills.sh` | `npx skills@latest add -g`（`agent-skills.json` の一覧を導入） |

インストーラは `curl | sh` で直接実行せず、一時ディレクトリに保存してから実行します。
そのため通信が途中で切れても、途中までのスクリプトは実行されません。
公式インストーラを使うツールは、Vite+ を除いて `~/.local/bin` に配置します。この場所は先に読み込む `path.sh` で PATH に
入っているため、各インストーラが `.zshrc` などの管理ファイルへ PATH 設定を追記することは
ありません。導入後は `--version` で起動を確認します。

公式インストーラを使うツールは、すでにコマンドがあり `--version` で起動できる場合は再導入しません。起動できない場合は
場所を示して停止します。jq が起動できない場合は mise での導入を試み、失敗しても警告を出して続行します。
更新は各ツールの仕組みに任せます
（Claude Code・Codex・Antigravity CLI は自動更新、mise は `mise self-update`）。
Codex は呼び出し元の `CODEX_INSTALL_DIR` に関わらず `~/.local/bin` へ導入します。
Antigravity CLI の公式インストーラは最後にシェル設定を書き換えるため、一時的な HOME で実行し、
`agy` 本体だけを `~/.local/bin` へ配置します。初回起動時に Google アカウントでサインインしてください。
Vite+ は `~/.local/share/vite-plus` へ配置し、Bash・zsh の設定が `~/.config/vite-plus/env` を
読み込みます。インストーラによるシェル設定の書き換えは無効にし、Node.js とパッケージマネージャーは
引き続き mise で管理します。更新は `vp upgrade` です。

`cf` は `mise install node pnpm` で用意した Node.js と pnpm で、毎回 `cf@latest` を導入します。
Vite+ のグローバル導入は専用の Node.js を用意するため、`cf` には pnpm を使います。
公開直後の最新版を導入できるように、pnpm の公開後の待機時間（`minimumReleaseAge`）から
`cf` 本体だけを除外します。依存パッケージには待機時間が適用されます。導入や起動確認に失敗した
場合は警告を出し、残りのセットアップを続けます。
コマンドの配置先は `$PNPM_HOME/bin` で、`PNPM_HOME` の既定値は `~/.local/share/pnpm` です。

新規導入時のバージョンは環境変数で指定できます。既に導入済みのツールには適用されません。
`CLAUDE_CODE_RELEASE` は `stable`（既定）・`latest` のチャネルか、具体的なバージョンです。

```sh
MISE_VERSION=v2026.11.12 CLAUDE_CODE_RELEASE=2.1.323 CODEX_RELEASE=0.171.0 VP_VERSION=1.10.0 ./.bin/install.sh
./.bin/install.sh --skip-tools   # ツール導入を行わない
```

インストーラスクリプトの取得には接続 20 秒・全体 120 秒のタイムアウトがあります。
導入中に中断（`Ctrl+C` や `SIGTERM`）した場合は、実行中のインストーラを止めて
一時ディレクトリを削除してから終了します。

### Go

Go はほかの mise ツールと違い、バージョンを固定せず `latest` を指定しています。
インストーラを再実行すると、新しいリリースがあれば追加で導入します。Go だけを更新する場合は
`mise install go` を実行します。Homebrew など mise 以外の `go` が PATH 上にあればそれを使い、
mise では導入しません。

mise は `GOBIN` を Go のバージョンごとのディレクトリに設定します。そのため Go が新しい
バージョンに切り替わった後は、`go install` で入れたコマンドを入れ直してください。

### GitHub CLI（gh）

gh は mise の aqua registry（`aqua:cli/cli`）から導入するため、Mac と Linux（WSL）で
同じ手順・同じバージョンになり、sudo も不要です。バージョンは
`.config/mise/global.toml` で他の mise ツールと一緒に更新します。
gh の導入処理では `mise install gh` を実行します。Node.js と pnpm は `cf` の導入処理で用意します。
固定バージョンが導入済みなら何もしません。Homebrew など mise 以外の gh が PATH 上に
あればそれを使います。

認証情報（`~/.config/gh/hosts.yml`）は管理対象外なので、初回だけ手動でログインします。
未ログインの場合はインストーラの最後にも案内を表示します。

```sh
gh auth login   # ブラウザまたはトークンで GitHub にログイン
```

git の通信は SSH を前提とし、`.config/gh/config.yml` の `git_protocol` も `ssh` にしています。
そのため `gh repo clone` や `gh pr checkout` も SSH の remote を使い、git の
credential helper の設定は不要です。

HTTPS の remote を使う場合だけ、`GH_PATH=gh gh auth setup-git` で gh を git の
credential helper に設定します。素の `gh auth setup-git` は実行中の gh の絶対パスを
`~/.gitconfig` に書き込みますが、mise の gh はバージョンごとのディレクトリにあるため、
gh を更新すると helper が見つからなくなります。`GH_PATH=gh` を付けると
`!gh auth git-credential` と書き込まれ、PATH（mise shims）から解決されます。

新しいツールを追加するときは、`.bin/install.d/<tool>.sh` に `install_<tool>` 関数を書き、
`install.sh` のモジュール一覧と呼び出し部分に追加します。

同じ内容のsymlinkは変更しないため、インストーラは再実行できます。

Bash・zsh 共通の `~/.config/shell/path.sh` で `~/.local/bin`、`~/.bin`、
mise の shims（`~/.local/share/mise/shims`）、`/usr/local/{bin,sbin}` と Homebrew の
`bin`・`sbin` を PATH の先頭側に追加します。Homebrew は `HOMEBREW_PREFIX`、`/opt/homebrew`、
`/usr/local`、Linuxbrew の順に探し、すでに PATH の後ろにある場合も前に移動します。
Homebrew で `make` を導入していれば、GNU make を `make` として使います。
Docker Desktop の `~/.docker/bin` があれば PATH の末尾に追加します。
`mise activate` は対話シェルの `.bashrc`・`.zshrc` でしか実行されないため、
スクリプト・エディタ・エージェント・`ssh host cmd` などの非対話シェルでは
shims 経由で gh などの mise 管理ツールを使います。対話シェルでは `mise activate` が
追加するパスが優先されます。
zsh は `.zprofile` と `.zshrc`、Bash は `.bash_profile` と `.bashrc` から読み込みます。
`cf` を含む pnpm のグローバルコマンドは、`~/.local/bin`、`~/.bin`、mise の shims に続き、
Homebrew や `/usr/local/bin` より先に検索されます。
ログインシェルを経由せず PATH も継承しないスクリプトでは、`~/.config/shell/path.sh` を読み込んでください。
Starship は Bash・zsh ともに `mise activate` の後に初期化します。インストール後に新しい
対話シェルを開くと、Neovim と同じ Catppuccin Macchiato の配色で、ディレクトリと Git の
情報を上段、言語バージョンと 2 秒以上かかったコマンドの実行時間を入力行に表示します。
WezTerm 以外の端末では、必要に応じて同梱の FiraCode Nerd Font を端末で選んでください。
`--skip-tools` でも `~/.config/starship.toml` はリンクされます。
既存のシェル設定は置き換え前にバックアップされるので、個人設定は必要に応じて戻してください。

インストール完了後は新しいターミナルを開くか、現在のシェルで次を実行してください。
インストーラの子プロセスから親シェルの PATH は変更できません。

```sh
. ~/.config/shell/path.sh
command -v nvim starship codex agy gh jq
nvim --version
```

Neovim は本体だけをコピーせず、`bin`・`lib`・`share` を一緒に配置します。
Apple Silicon / Intel Mac と Linux（WSLを含む）の arm64 / x86_64 に対応します。
PATH 上にある Neovim は起動・runtime・`vim.lsp.enable` API を確認して再利用します。
Neovim 0.11 以上が必要です。新規導入の既定は `v0.12.5` で、各配布物の SHA-256 は
`.bin/nvim-versions.tsv` で管理します。追加登録済みの別バージョンを選ぶ場合は、
次のように指定します。

```sh
./.bin/install.sh --nvim-version v0.12.5
```

取得済みの公式アーカイブを使う場合は、選択したバージョンと配布名に対応する
チェックサムが一致することを確認してから展開します。

```sh
NVIM_VERSION=v0.12.5 NVIM_ARCHIVE="$PWD/nvim-macos-arm64.tar.gz" ./.bin/install.sh
```

既存の Neovim が 0.11 未満、起動不能、API または runtime 不足の場合は場所と理由を示して
停止します。`~/.local/opt/nvim-<platform>/` に不完全な配置が残った場合は、その配置を
確認して別の場所へ移してから再実行してください。導入は一時ディレクトリで検証後に
配置するため、通常の失敗や割り込みで途中ファイルを残しません。

配布形式は [Neovim公式インストール手順](https://github.com/neovim/neovim/blob/master/INSTALL.md)
に沿っています。初回の通常起動では lazy.nvim とプラグインの取得にもネット接続が必要です。
回帰テストは `./tests/install.sh` で実行できます。GitHub Actions では macOS arm64 / Intel と
Linux x86_64 / arm64 上で故障系テストと公式配布の実起動を確認します。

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

### Mac で環境構築を完結させる修正計画

対応済みの範囲は、Bash・zsh 共通の PATH、Neovim の取得・配置、Starship の設定と初期化、
WezTerm の Windows 専用設定の条件分岐、mise・gh・Starship・Claude Code・Codex・Antigravity CLI 本体の自動導入です。

1. `mise install` と Herdr integration を含むセットアップを、明示的なオプションで
   実行できるようにする。
2. Mac arm64 / Intel と WSL のクリーン環境で、初回導入・再実行・通信失敗時の動作と
   `nvim`・`starship`・`codex`・`claude` の起動を確認する。


Herdrはmiseでバージョンを固定してインストールします。Herdrの設定ファイルだけを
`~/.config/herdr/config.toml`へsymlinkし、ログやセッション状態はHOME側に残します。
Codex integrationは`~/.codex/hooks.json`と`config.toml`を更新します。公式Herdr skillは
`agent-skills.json`からグローバルに導入します。

WezTermは端末エミュレーターとして引き続き使います。workspace、tab、pane、copy modeの
操作はHerdrが担当します。prefixは`Ctrl+G`で、pane分割は`d`（左右）/`r`（上下）、
移動は`h/j/k/l`、zoomは`z`、resize modeは`s`です。tab切替は`Tab`/`Shift+Tab`、
pane巡回は`Ctrl+Tab`/`Ctrl+Shift+Tab`、tab並べ替えは`Shift+[`/`Shift+]`です。

この環境のmiseでHerdrのGitHub artifact attestationがTSA証明書検証エラーになる場合は、
リリースのSHA-256を照合したうえで、GitHub attestation検証だけを一時的に無効化して
インストールできます（SLSA provenance検証は引き続き実行されます）。

```sh
MISE_GITHUB_ATTESTATIONS=false mise install github:herdrdev/herdr@0.9.1
```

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
残りを続行します。Node.jsはPATH上の`npx`、なければmiseで導入したものを使います。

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
