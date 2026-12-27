# laptop から desktop の herdr-core につなぐ

laptop の herdr-app から、desktop の WSL で動いている herdr-core（`hc`）につなぎ、
desktop と同じ space・タブで作業する手順です。IP アドレスやユーザー名は例に置き換えています。

## 仕組み

```text
laptop                                   desktop
+------------------------+               +------------------------+
| Windows: herdr-app     |               | Windows: herdr-app     |
|   |                    |               |   |                    |
| WSL: hc --- ssh -------+-- Tailscale ->| WSL: sshd --- hc       |
+------------------------+               +------------------------+
```

どちらの app も WSL モードで動き、その WSL の core につながります。

- space・タブ・端末の中身は desktop の core が持っています。同じ core を見る app は、
  laptop でも desktop でも同じ space が見え、入力もリアルタイムで同期します。
- laptop の app には laptop の core が要ります。laptop の core が desktop を
  「machine」として登録し、SSH で中継します。laptop 自身の WSL の space も並べて使えます。
- 経路には、両方の WSL に入れた Tailscale を使います。Windows 側の Tailscale とは別の端末として
  tailnet に参加します。

## desktop の準備

1. WSL で systemd を有効にします（`/etc/wsl.conf` の `[boot]` に `systemd=true`）。
2. Tailscale と SSH サーバーを入れます。
   ```sh
   curl -fsSL https://tailscale.com/install.sh | sh
   sudo tailscale up
   tailscale ip -4                      # desktop の IP（以下 100.x.y.z）
   sudo apt install openssh-server
   sudo systemctl enable --now ssh
   ```
3. 誰もログインしていないときも端末が止まらないようにします。
   - `loginctl show-user "$USER" -p Linger` が `Linger=yes` であること。
     `hc machine add` が自動で有効にしようとします。できなかったときは
     `sudo loginctl enable-linger -- "$USER"` を実行します。
   - Windows の `%USERPROFILE%\.wslconfig` に次を書き、使っていない WSL が止まらないようにします。
     ```ini
     [general]
     instanceIdleTimeout=-1
     ```
   - Windows の電源設定で、電源接続時にスリープや休止状態にならないようにします。
4. herdr-core を入れます（`./.bin/install.sh --with-herdr-core --with-herdr-app`）。

## laptop の準備

1. herdr-app と herdr-core を入れます（`./.bin/install.sh --with-herdr-core --with-herdr-app`）。
2. WSL に Tailscale を入れ、desktop と同じ tailnet に参加します。
   ```sh
   curl -fsSL https://tailscale.com/install.sh | sh
   sudo tailscale up
   ```
   続けて、MTU を引き上げるサービスを入れます（`sudo` のパスワードを聞かれます）。
   理由は [SSH が途中で止まるとき](#ssh-が途中で止まるとき) を参照してください。
   ```sh
   ./.bin/install.sh --with-wsl-mtu
   ```
3. **laptop の WSL で**、desktop 接続専用の SSH 鍵を作って desktop に登録します。
   パスワードを聞かれるのはこの 1 回だけです。
   ```sh
   ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519_herdr -N '' -C herdr-laptop
   ssh-copy-id -i ~/.ssh/id_ed25519_herdr.pub user@100.x.y.z
   ```
4. `~/.ssh/config` に desktop を登録します。
   ```text
   Host desktop
     HostName 100.x.y.z
     User user
     IdentityFile ~/.ssh/id_ed25519_herdr
     IdentitiesOnly yes
     ServerAliveInterval 30
   ```
5. パスワードなしでつながることを確かめてから、machine として追加します。
   ```sh
   ssh -o BatchMode=yes desktop true && echo OK
   hc machine add desktop
   hc machine ls
   ```

これで laptop の app に desktop の space が出ます。desktop に新しい space を作るときは、
app の新規 space で machine に `desktop` を選ぶか、`herdr-app do space.new --machine desktop
--folder <desktop 上のパス> --name <名前>` を使います。

## SSH が途中で止まるとき

`ping` は通り、ポート 22 にもつながるのに、`ssh` が鍵交換（`expecting SSH2_MSG_KEX_ECDH_REPLY`）で
タイムアウトし、`hc machine ls` の `desktop` が `unreachable` になる場合は、MTU を確認します。

```sh
ip -o link show eth0         # mtu を見る
ip -o link show tailscale0
```

WSL の `eth0` は MTU が 1280 になることがあり、`tailscale0`（1280）と同じ値です。Tailscale
（WireGuard）は外側に最大 80 バイトのヘッダーを足すため、大きいパケットが `eth0` から出られず、
失われます。`--with-wsl-mtu` で入る `dotfiles-wsl-mtu.service` は WSL の起動時に動き、既定経路の
インターフェースの MTU が 1360 より小さければ 1360 に引き上げます。起動中に値が戻る場合に備え、
10 秒ごとに確認します。1360 以上の値は変えません。

```sh
systemctl status dotfiles-wsl-mtu   # 状態
journalctl -u dotfiles-wsl-mtu      # 引き上げた記録
hc machine login desktop            # すぐにつなぎ直す
```

リポジトリの `system/wsl-mtu/` を変えたときは、`--with-wsl-mtu` を付けてインストーラを
実行し直します（root 所有のコピーを置いているため、symlink のようには反映されません）。
やめるときは次を実行します。

```sh
sudo systemctl disable --now dotfiles-wsl-mtu
sudo rm /etc/systemd/system/dotfiles-wsl-mtu.service /usr/local/sbin/dotfiles-wsl-mtu
sudo systemctl daemon-reload
```

## 鍵にする理由

laptop の core は desktop への SSH 接続を張りっぱなしにして使います。パスワードで追加すると、
laptop のスリープ・回線の切り替え・desktop の再起動で接続が切れたときに、machine が
`needs_login` になって止まります。裏で動く core はパスワードを打てないためです。
そのたびに `hc machine login desktop` でパスワードを打ち直す必要があります。

鍵を登録しておけば、切れても core が自分でつなぎ直します（間隔は最長 10 分）。すぐに
つなぎ直したいときは `hc machine login desktop` を実行します。

鍵にパスフレーズを付けないのは、付けると laptop の WSL を再起動するたびに `ssh-add` が要り、
そのあいだ自動でつなぎ直せないためです。この鍵は desktop 接続専用にしておき、laptop を
なくしたときなどは desktop の `~/.ssh/authorized_keys` から `herdr-laptop` の行を消して無効にします。

## 鍵の作成を desktop で実行してしまったとき

鍵は接続する側（laptop）で作ります。desktop で「laptop の準備」の手順 3（鍵の作成と登録）を実行してしまった場合は、desktop で
次の 3 つを片付けます。

- `~/.ssh/id_ed25519_herdr` と `~/.ssh/id_ed25519_herdr.pub`
- `~/.ssh/authorized_keys` のうち、desktop で作った公開鍵と同じ行
  （`ssh-keygen -lf` の指紋で laptop の鍵と見分けます。コメントは同じ `herdr-laptop` です）

## 採らなかった方法

| 方法 | 採らなかった理由 |
| --- | --- |
| laptop の Windows 側の Tailscale を経由する | WSL から tailnet の名前を引けないことがあり、経路も分かりにくい |
| Tailscale SSH | ときどきブラウザでの再認証を求められ、そのあいだ裏の core がつなぎ直せない |
| パスワード認証のまま使う | 接続が切れるたびに `hc machine login` が要る |
| ターミナルから `ssh` して `hc attach` | 端末単位でしか見られず、space やタブが出ない |
| Herdr（TUI）の `herdr --remote` | hc とは別のサーバーで、app の space は見えない |
