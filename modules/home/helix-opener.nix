{
  config,
  lib,
  pkgs,
  ...
}:

let
  appName = "Helix Opener";
  bundleId = "local.dotfiles.helix-opener";
  appPath = "${config.home.homeDirectory}/Applications/${appName}.app";
  lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister";

  # macOS は .sql の型を知らないので、プレーンテキストの一種として宣言する。
  # これで Quick Look でもテキストとして表示される
  importedTypes = builtins.toJSON [
    {
      UTTypeIdentifier = "org.iso.sql";
      UTTypeDescription = "SQL";
      UTTypeConformsTo = [ "public.plain-text" ];
      UTTypeTagSpecification."public.filename-extension" = [ "sql" ];
    }
  ];
  documentTypes = builtins.toJSON [
    {
      CFBundleTypeName = "SQL";
      CFBundleTypeRole = "Editor";
      LSHandlerRank = "Default";
      LSItemContentTypes = [ "org.iso.sql" ];
    }
  ];

  # Finder から開いたファイルを Ghostty の新しいウィンドウの Helix で開くアプリを作る。
  # Helix は GUI アプリではなく、ファイルの既定アプリに直接は指定できないため。
  # osacompile は Ghostty の AppleScript 定義を読むので、Nix のビルド環境ではなく
  # activation で実行する
  install = pkgs.writeShellScript "install-helix-opener" ''
    set -eu
    app=${lib.escapeShellArg appPath}
    stamp="$app/Contents/Resources/build-stamp"

    if [ ! -d /Applications/Ghostty.app ]; then
      echo "helix-opener: Ghostty が無いためスキップします" >&2
      exit 0
    fi

    # 作り直すと署名が変わり、Ghostty を操作する許可を macOS に再度求められる。
    # このスクリプト自身のパスは内容が変わったときだけ変わるので、それを目印にする
    if [ "$(cat "$stamp" 2>/dev/null)" != "$0" ]; then
      tmp=$(/usr/bin/mktemp -d)
      trap '/bin/rm -rf "$tmp"' EXIT
      new="$tmp/${appName}.app"

      /usr/bin/osacompile -o "$new" ${../../config/helix-opener/open.applescript}
      plist="$new/Contents/Info.plist"
      /usr/bin/plutil -replace CFBundleIdentifier -string ${bundleId} "$plist"
      /usr/bin/plutil -replace CFBundleDocumentTypes -json ${lib.escapeShellArg documentTypes} "$plist"
      /usr/bin/plutil -replace UTImportedTypeDeclarations -json ${lib.escapeShellArg importedTypes} "$plist"
      printf '%s' "$0" > "$new/Contents/Resources/build-stamp"
      /usr/bin/codesign --force --sign - "$new"

      /bin/mkdir -p "$(/usr/bin/dirname "$app")"
      /bin/rm -rf "$app"
      /bin/mv "$new" "$app"
      ${lsregister} -f "$app"
    fi

    ${pkgs.duti}/bin/duti -s ${bundleId} org.iso.sql all
  '';
in
{
  home.activation.helixOpener = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD ${install}
  '';
}
