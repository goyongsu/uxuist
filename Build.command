#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo 'Сборка доступна только на macOS.'; exit 1; fi
if ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
  echo 'Установи инструменты Apple: xcode-select --install. После установки запусти Build.command повторно.'
  /usr/bin/xcode-select --install || true
  exit 1
fi
ROOT="$PWD"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/uxuist.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/uxuist.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
ARCH="$(uname -m)"
SDK="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"
/usr/bin/xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library -O -target "$ARCH-apple-macosx13.0" -sdk "$SDK" "$ROOT"/Sources/AppRestore/*.swift -o "$APP/Contents/MacOS/uxuist"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/Resources/Login.command" "$APP/Contents/Resources/Login.command"
chmod +x "$APP/Contents/Resources/Login.command"
/usr/bin/codesign --force --sign - "$APP"
mkdir -p "$ROOT/Build"
if [[ -e "$ROOT/Build/uxuist.app" ]]; then
  mv "$ROOT/Build/uxuist.app" "$ROOT/Build/uxuist-$(date +%Y%m%d-%H%M%S)-$$.app"
fi
mv "$APP" "$ROOT/Build/uxuist.app"
echo "Готово: $ROOT/Build/uxuist.app"
/usr/bin/open "$ROOT/Build/uxuist.app"
