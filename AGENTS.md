# AGENTS.md

macOS (aarch64-darwin) 向けの dotfiles リポジトリ。Nix Flakes + Home Manager で宣言的に管理している。Homebrew で管理していたツールは段階的に Nix へ移行中。

## コマンド

```bash
# 適用せずにビルドだけ確認
home-manager build --flake .

# 設定を適用
home-manager switch --flake . -b backup

# フォーマット
nixfmt flake.nix home.nix modules/home/*.nix modules/programs/*.nix
```

## 構成

`flake.nix` → `home.nix` → `modules/` の順に読み込まれる。

- `home.nix` — imports とコア設定（ユーザー名、環境変数）のみ。ツールの設定は直接書かず、必ず `modules/` に分ける
- `modules/home/packages.nix` — 設定不要なパッケージ
- `modules/home/files.nix` — `config/` 以下の設定ファイルを配置する。基本はシンボリックリンクで、zellij と Herdr App の設定は activation で実体ファイルとしてコピーする（zellij は symlink だと変更を検知できず、Herdr App は設定ファイルを自分で書き換えるため）
- `modules/home/helix-opener.nix` — Finder から開いた .sql を Ghostty の新しいウィンドウの Helix で開くアプリ（`~/Applications/Helix Opener.app`）を activation で作り、.sql の既定アプリに設定する。スクリプト本体は `config/helix-opener/open.applescript`
- `modules/home/clip-annotate.nix` — クリップボードの画像に枠・ハイライト・矢印・文字・番号・モザイクを描き込むアプリ（`~/Applications/Clip Annotate.app`）を activation で作る。macOS の `swiftc` でビルドするので Command Line Tools が必要。ソースは `config/clip-annotate/main.swift`
- `modules/programs/*.nix` — 設定を伴うツール（shell / cli / git / helix）。`config/zsh/.zshrc` は `shell.nix` から `builtins.readFile` で読み込む
- `config/raycast/extensions/drive-search/` — 公開リポジトリ [cm-kitagawa-zempei/raycast-drive-search](https://github.com/cm-kitagawa-zempei/raycast-drive-search) の git submodule。変更は submodule 側にコミット・push し、dotfiles では `git submodule update --remote` で参照先を更新する
- `config/raycast/extensions/kot-slack/` — KING OF TIME の打刻に合わせて Slack に投稿する自作 Raycast 拡張。このリポジトリで直接管理する
- Raycast 拡張はどちらも Nix 管理外で、`pnpm install && pnpm run dev` で Raycast に登録する

## 規約

- ツールを追加するとき、設定不要なら `modules/home/packages.nix`、設定があるなら `modules/programs/*.nix` で `programs.<name>` を使う。シェル統合があれば `enableZshIntegration = true` を使う
- コミットメッセージは `<type>: <description>`（type: feat/fix/refactor/docs/chore）。Co-Authored-By は付けない
- シークレット、個人情報、他の環境で動かない絶対パスはコミットしない

## Nix 管理外のツール

次のツールは意図的に Nix 管理外に置いている。`modules/home/packages.nix` へ戻さないこと。設定ファイルは Nix 管理を続ける。

- `herdr` — 公式インストーラ（`curl -fsSL https://herdr.dev/install.sh | sh`）と `herdr update` で管理する。リリースが速く、nixpkgs では数世代遅れるため。設定は `config/herdr/` にあり、`modules/home/files.nix` でリンクする
- Herdr App と herdr-core — 公式インストーラ（`curl -fsSL https://releases.herdr.dev/app/install.sh | sh`）で入れる。`~/Applications/Herdr.app` と `hc` コマンドが入り、App は自分で更新する。TUI の `herdr` とは別のプログラムで、設定もエージェントも共有しない。設定は `config/herdr-app/` にあり、`modules/home/files.nix` の activation で `~/.config/herdr-app/` にコピーする。herdr-core の設定は `config/herdr-core/config.toml` で、`~/.config/herdr-core/` にリンクする
  - 管理しているのは `keys.json`、`settings.json`、`layouts/main-tree.json` と、`mods/` 以下の自作 mod（`changes-tree`、`files-hx`、`actions`、`side-projects`）だけ。`config/herdr-app/` に置いたファイルはすべてコピーされる。App が生成するファイル（`gpui-kit.d.ts`、`jsconfig.json`）や状態ファイルは置かない
  - App は設定画面の操作などで `settings.json` と `layouts/main-tree.json` を書き換える。App 側で変えた内容を残すときは、`home-manager switch` の前に `config/herdr-app/` へ書き戻す。書き戻さずに switch すると、App 側のファイルは `<名前>.hm-backup` に退避されてリポジトリの内容で上書きされる
  - `main-tree` レイアウトは付属の `main` の複製。`changes-tree`（Changes パネルをツリー表示にしたもの）と `files-hx`（ファイルのクリックで隣のペインに Helix を開く）は付属の `changes` と `files` の複製。`side-projects` は付属のサイドバー `sheet-side` の複製で、space をプロジェクト単位でまとめる（git リポジトリではないフォルダにいる space の下に、そのフォルダ以下の space と worktree を入れ子で並べる。変更は `spaces.js` だけ）。複製は App の更新に追従しない
  - `actions` は画面に何も描かない mod で、`keys.json` の `actions.<command>` を受けてパネルの開閉と popup（シェル、yazi、lazygit）、前後のプロンプト行へのスクロール、選択した文字を引用にして入力欄へ貼り付ける操作を行う。表示中の枠にしかコマンドが届かないので、レイアウトの `work-bottom` に置いている
  - herdr-core は Finder から起動されると Nix の PATH を持たない。mod から `hx`、`yazi`、`lazygit` を起動するときは `/bin/zsh -ic 'exec ...'` を経由する
  - mod を新しく作るときは `mod.json` を `main.js` より先に置く。App の実行中に `main.js` だけが先に見えると、その mod がレイアウトの端に自動で追加される
- herdr のプラグイン — 新しいマシンでは手動で入れる: `herdr plugin install maro114510/herdr-toggle-popup`（alt+f で popup シェルを開閉。tmux が必要）。設定の `config/herdr/toggle-popup.toml` とキーバインドは Nix 管理
