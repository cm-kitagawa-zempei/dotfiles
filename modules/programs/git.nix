{ pkgs, ... }:

let
  # 引数の git コマンドの差分をファイル全体のコンテキスト付きで less に表示する。
  # less で s を押すと、見ている位置を保って通常表示と side-by-side を切り替え、
  # q で終了する。
  # s は visual（LESSEDIT のコマンド）で画面の先頭行の番号を書き出し、続けて
  # Ctrl+_ を入力したのと同じ扱いで終了コード115（s の ASCII 値）を返して終わる。
  # macOS 付属の less は終了コードの指定を無視するので nixpkgs の less を使う
  lesskey = pkgs.writeText "lazygit-full-diff-lesskey" ''
    #command
    s visual ^_
    ^_ quit s
  '';
  # 表示中のファイルの行番号を、もう一方の表示で同じ行にあたる行番号に変換する。
  # 折り返しや変更行の並びで行数が異なるので、delta が付ける変更前後の行番号で照合する
  mapLine = pkgs.writeText "lazygit-full-diff-map-line.pl" ''
    use strict;
    use warnings;
    use utf8;
    use open qw(:std :encoding(UTF-8));

    # 各行に対応する「hunk の通し番号 + 変更前(o)・変更後(n) + 行番号」の一覧を返す
    sub keys_by_line {
      my ($path) = @_;
      open(my $fh, "<", $path) or die "$path: $!";
      my $hunk = 0;
      my @rows = ([]);
      while (my $line = <$fh>) {
        $line =~ s/\e\[[0-9;]*[A-Za-z]//g;
        $line =~ s/\e\][^\e\a]*(?:\a|\e\\)//g;
        $hunk++ if $line =~ /^─+┐$/;
        my ($old, $new) = ("", "");
        if ($line =~ /^([ \d]+)⋮([ \d]+)│/) {
          ($old, $new) = ($1, $2);
        } elsif ($line =~ /^│([ \d]{4,})│(?:.*?│([ \d]{4,})│)?/) {
          ($old, $new) = ($1, $2 // "");
        }
        my @keys;
        push @keys, "$hunk:o$1" if $old =~ /(\d+)/;
        push @keys, "$hunk:n$1" if $new =~ /(\d+)/;
        push @rows, \@keys;
      }
      return @rows;
    }

    my ($from, $to, $top) = @ARGV;
    my @from = keys_by_line($from);
    my @to = keys_by_line($to);
    my $n = $top;
    $n = $#from if $n > $#from;
    # 折り返しの続きの行には番号がないので、番号のある行までさかのぼる
    $n-- while $n > 0 && !@{$from[$n]};
    if ($n > 0) {
      my %want = map { $_ => 1 } @{$from[$n]};
      for my $i (1 .. $#to) {
        if (grep { $want{$_} } @{$to[$i]}) {
          $top = $i;
          last;
        }
      }
    }
    print "$top\n";
  '';
  fullDiff = pkgs.writeShellScript "lazygit-full-diff" ''
    dir=$(mktemp -d) || exit 1
    trap 'rm -r "$dir"' EXIT
    git "$@" > "$dir/diff" || exit

    render() {
      delta --dark --paging=never "--$1" --width="$(tput cols)" < "$dir/diff" > "$dir/$1"
    }

    mode=line-numbers
    other=side-by-side
    top=1
    render "$mode"
    while true; do
      # LESSEDIT では「.」が特別な記号になるので、書き出し先は「.」を含まない相対パスにする
      (
        cd "$dir" || exit
        LESSEDIT="echo %lt > top" \
          ${pkgs.less}/bin/less -R -L --lesskey-src=${lesskey} "+''${top}g" "$mode"
      )
      [ $? -eq 115 ] || break
      render "$other"
      top=$(${pkgs.perl}/bin/perl ${mapLine} "$dir/$mode" "$dir/$other" "$(cat "$dir/top")")
      previous=$mode
      mode=$other
      other=$previous
    done
  '';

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
      customCommands = [
        {
          key = "V";
          context = "commitFiles";
          description = "ファイル全体を差分付きで表示（s で side-by-side 切り替え）";
          command = "${fullDiff} show --no-ext-diff -U99999 {{.SelectedCommit.Hash}} -- {{.SelectedCommitFile.Name | quote}}";
          output = "terminal";
        }
        {
          key = "V";
          context = "files";
          description = "ファイル全体を差分付きで表示（s で side-by-side 切り替え）";
          command = "${fullDiff} diff --no-ext-diff -U99999 HEAD -- {{.SelectedFile.Name | quote}}";
          output = "terminal";
        }
      ];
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
