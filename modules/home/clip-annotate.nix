{
  config,
  lib,
  pkgs,
  ...
}:

let
  appName = "Clip Annotate";
  bundleId = "local.dotfiles.clip-annotate";
  appPath = "${config.home.homeDirectory}/Applications/${appName}.app";
  lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister";

  infoPlist = pkgs.writeText "clip-annotate-Info.plist" (
    lib.generators.toPlist { escape = true; } {
      CFBundleName = appName;
      CFBundleDisplayName = appName;
      CFBundleIdentifier = bundleId;
      CFBundleExecutable = "clip-annotate";
      CFBundleIconFile = "AppIcon";
      CFBundlePackageType = "APPL";
      CFBundleShortVersionString = "1.0";
      CFBundleVersion = "1";
      LSMinimumSystemVersion = "13.0";
      NSHighResolutionCapable = true;
      NSPrincipalClass = "NSApplication";
      # 画像ファイルの「このアプリケーションで開く」に出す。既定アプリにはしない
      CFBundleDocumentTypes = [
        {
          CFBundleTypeName = "Image";
          CFBundleTypeRole = "Editor";
          LSHandlerRank = "Alternate";
          LSItemContentTypes = [ "public.image" ];
        }
      ];
    }
  );

  # アイコンの AppIcon.icns は config/clip-annotate/icon.swift が描いた絵から作ったもの。
  # 絵を変えるときは `swift icon.swift icon.png` で 1024x1024 の PNG を出し、
  # sips で各サイズを AppIcon.iconset に並べて `iconutil -c icns AppIcon.iconset` で作り直す

  # クリップボードの画像に枠や矢印、文字を描き込むアプリを作る。
  # AppKit を使うので、Nix のビルド環境ではなく macOS の swiftc で activation 時にビルドする
  install = pkgs.writeShellScript "install-clip-annotate" ''
    set -eu
    app=${lib.escapeShellArg appPath}
    stamp="$app/Contents/Resources/build-stamp"

    if [ ! -x /usr/bin/swiftc ] || ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
      echo "clip-annotate: Command Line Tools が無いためスキップします" >&2
      exit 0
    fi

    # このスクリプト自身のパスは、ソースか設定が変わったときだけ変わる。
    # 変わっていなければビルドし直さない
    if [ "$(cat "$stamp" 2>/dev/null)" != "$0" ]; then
      tmp=$(/usr/bin/mktemp -d)
      trap '/bin/rm -rf "$tmp"' EXIT
      new="$tmp/${appName}.app"

      /bin/mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
      # Nix が設定した SDK やコンパイラの環境変数を swiftc に渡さない
      /usr/bin/env -i HOME="$HOME" PATH=/usr/bin:/bin \
        /usr/bin/swiftc -O -o "$new/Contents/MacOS/clip-annotate" \
        ${../../config/clip-annotate/main.swift}
      /bin/cp ${infoPlist} "$new/Contents/Info.plist"
      /bin/cp ${../../config/clip-annotate/AppIcon.icns} "$new/Contents/Resources/AppIcon.icns"
      /bin/chmod 644 "$new/Contents/Info.plist" "$new/Contents/Resources/AppIcon.icns"
      printf '%s' "$0" > "$new/Contents/Resources/build-stamp"
      /usr/bin/codesign --force --sign - "$new"

      /bin/mkdir -p "$(/usr/bin/dirname "$app")"
      /bin/rm -rf "$app"
      /bin/mv "$new" "$app"
      ${lsregister} -f "$app"
    fi
  '';
in
{
  home.activation.clipAnnotate = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD ${install}
  '';
}
