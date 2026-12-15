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
- `modules/home/files.nix` — `config/` 以下の設定ファイルをシンボリックリンクする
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
- herdr のプラグイン — 新しいマシンでは手動で入れる: `herdr plugin install maro114510/herdr-toggle-popup`（alt+f で popup シェルを開閉。tmux が必要）。設定の `config/herdr/toggle-popup.toml` とキーバインドは Nix 管理
