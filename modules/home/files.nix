{
  config,
  lib,
  pkgs,
  ...
}:

let
  tree-sitter-sql = pkgs.tree-sitter-grammars.tree-sitter-sql.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../programs/patches/tree-sitter-sql-number.patch ];
  });
in
{
  # Home Manager is pretty good at managing dotfiles. The primary way to manage
  # plain files is through 'home.file'.
  home.file = {
    # # Building this configuration will create a copy of 'dotfiles/screenrc' in
    # # the Nix store. Activating the configuration will then make '~/.screenrc' a
    # # symlink to the Nix store copy.
    # ".screenrc".source = dotfiles/screenrc;

    # # You can also set the file content immediately.
    # ".gradle/gradle.properties".text = ''
    #   org.gradle.console=verbose
    #   org.gradle.daemon.idletimeout=3600000
    # '';
  };

  xdg.configFile = {
    # Helix script
    "helix/lazygit-picker.sh" = {
      source = ../../config/helix/lazygit-picker.sh;
      executable = true;
    };
    "helix/yazi-picker.sh" = {
      source = ../../config/helix/yazi-picker.sh;
      executable = true;
    };
    # dbt の SQL 用ハイライト（modules/programs/helix.nix の dbt 言語）。
    # Helix の同梱 grammar に twig は無いため nixpkgs のビルド済み parser を置く
    "helix/runtime/queries/dbt".source = ../../config/helix/runtime/queries/dbt;
    "helix/runtime/grammars/twig.so".source = "${pkgs.tree-sitter-grammars.tree-sitter-twig}/parser";
    # Helix 同梱の SQL grammar は Snowflake の number(38, 0) を解析できず、
    # その行以降のハイライトが崩れる。number を numeric と同じ扱いにするパッチを当てた
    # parser で同梱版を置き換える（nixpkgs の版は db.schema.table 形式の名前も解析できる）
    "helix/runtime/grammars/sql.so".source = "${tree-sitter-sql}/parser";

    # herdr は本体を Nix 管理外（公式インストーラ + herdr update）に置き、
    # 設定ファイルのみここで管理する。理由は AGENTS.md「Nix 管理外のツール」を参照。
    # 変更後は herdr server reload-config で反映
    "herdr/config.toml".source = ../../config/herdr/config.toml;
    "herdr/herdr-resize.sh" = {
      source = ../../config/herdr/herdr-resize.sh;
      executable = true;
    };
    # herdr-toggle-popup プラグインの設定。プラグイン本体は
    # `herdr plugin install maro114510/herdr-toggle-popup` で別途入れる
    "herdr/plugins/config/maro114510.toggle-popup/config.toml".source =
      ../../config/herdr/toggle-popup.toml;
    # herdr-core（Herdr App が使うターミナルのサーバー）の設定
    "herdr-core/config.toml".source = ../../config/herdr-core/config.toml;
  };

  # zellij は config.kdl を監視して既存セッションにも変更を反映するが、
  # symlink だと検知されないため実体ファイルとしてコピー配置する。
  # https://github.com/zellij-org/zellij/issues/3992
  home.activation.zellijConfigCopy = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD rm -f ${config.xdg.configHome}/zellij/config.kdl
    $DRY_RUN_CMD install -Dm644 ${../../config/zellij/config.kdl} \
      ${config.xdg.configHome}/zellij/config.kdl
  '';

  # Herdr App は設定画面やレイアウトの操作で settings.json などを自分で書き換えるため、
  # 読み取り専用の symlink ではなく実体ファイルとしてコピー配置する。
  # App 側で変えた内容がリポジトリと違う場合は、上書きする前に <名前>.hm-backup へ退避する。
  # 残したい変更は config/herdr-app/ に書き戻してからコミットする。
  # App が生成するファイル（gpui-kit.d.ts、jsconfig.json、状態ファイル）は管理しない。
  home.activation.herdrAppConfigCopy = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    herdrAppSrc=${../../config/herdr-app}
    herdrAppDst=${config.xdg.configHome}/herdr-app
    # config/herdr-app/ 以下のファイルをすべて配置する。mod.json を先に置くのは、
    # App の実行中に main.js だけが先に見えると、その mod が画面の端に自動で追加されるため。
    for f in \
      $(cd "$herdrAppSrc" && find . -type f -name mod.json | sort) \
      $(cd "$herdrAppSrc" && find . -type f ! -name mod.json | sort); do
      f=''${f#./}
      if [ -e "$herdrAppDst/$f" ]; then
        if cmp -s "$herdrAppSrc/$f" "$herdrAppDst/$f"; then
          continue
        fi
        echo "herdr-app: $f がリポジトリと違うため $f.hm-backup に退避して上書きします"
        $DRY_RUN_CMD cp -p "$herdrAppDst/$f" "$herdrAppDst/$f.hm-backup"
      fi
      $DRY_RUN_CMD install -Dm644 "$herdrAppSrc/$f" "$herdrAppDst/$f"
    done
  '';
}
