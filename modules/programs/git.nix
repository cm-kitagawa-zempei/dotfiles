{ ... }:

let
  # chooseTarget は Helix の :open に渡す文字列になるシェルの式。
  # 行を指定するときは「パス:行番号」の形式にする
  helixOrHx =
    chooseTarget: hxArg:
    ''if [ -n "$HELIX_LAZYGIT_CHOOSER" ]; then printf '%s\n' "${chooseTarget}" > "$HELIX_LAZYGIT_CHOOSER" && kill $PPID; else hx -- ${hxArg}; fi'';
in
{
  programs.lazygit = {
    enable = true;
    settings = {
      gui = {
        nerdFontsVersion = "3";
        # コミットグラフを罫線文字で描く。auto はターミナルの名乗りが Ghostty だと
        # 専用の描画文字を使い、Herdr App では表示できない
        commitGraphStyle = "classic";
      };
      git = {
        diffRenderers = [
          {
            command = ''
              delta --dark --paging=never --line-numbers --hyperlinks \
                --hyperlinks-file-link-format="lazygit-edit://{path}:{line}"
            '';
          }
        ];
      };
      os = {
        editPreset = "helix (hx)";
        # Helix の C-l（config/helix/lazygit-picker.sh）から起動したときは
        # HELIX_LAZYGIT_CHOOSER が設定される。その場合は hx を入れ子で起動せず、
        # パスを書き出して lazygit（$PPID）を終了させ、呼び出し元の Helix に
        # 開かせる。単体で起動したときはプリセットどおり hx で開く
        edit = helixOrHx "$(realpath {{filename}})" "{{filename}}";
        editAtLine = helixOrHx "$(realpath {{filename}}):{{line}}" "{{filename}}:{{line}}";
        editAtLineAndWait = helixOrHx "$(realpath {{filename}}):{{line}}" "{{filename}}:{{line}}";
        openDirInEditor = helixOrHx "$(realpath {{dir}})" "{{dir}}";
      };
    };
  };

  programs.delta = {
    enable = true;
  };

  programs.gh = {
    enable = true;
    gitCredentialHelper.enable = true;
  };
}
