#!/usr/bin/env bash
# Собирает «ISP Check.app» и ispcheck-macos-universal.dmg из готового бинаря.
# Использование: package.sh <бинарь> <версия> <папка-вывода>
# Запускать из корня репозитория (берёт favicon.ico для иконки, если он есть).
set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo "Usage: bash packaging/macos/package.sh <universal-binary> <version> <output-dir>" >&2
  exit 2
fi

BIN="$1"
VERSION="$2"
OUT="$3"
# Reject source files, scripts and single-architecture binaries before touching the output.
if ! lipo "$BIN" -verify_arch arm64 x86_64; then
  echo "Expected a universal Mach-O executable (arm64 and x86_64): $BIN" >&2
  exit 1
fi

APP_NAME="ISP Check"             # имя приложения (в Finder и Launchpad)
BUNDLE_ID="com.example.ispcheck" # замените на свой идентификатор (обратная запись домена)
EXE="ispcheck"
DMG="$OUT/ispcheck-macos-universal.dmg"

mkdir -p "$OUT"
WORK="$(mktemp -d "$OUT/.ispcheck.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
STAGE="$WORK/dmg"
APP="$STAGE/$APP_NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$EXE"
chmod 755 "$APP/Contents/MacOS/$EXE"

# Иконка: favicon.ico -> AppIcon.icns (если файла нет, будет стандартная)
ICON_XML=""
if [ -f favicon.ico ]; then
  T="$WORK"
  sips -s format png favicon.ico --out "$T/base.png" >/dev/null
  mkdir "$T/AppIcon.iconset"
  for s in 16 32 128 256 512; do
    sips -z "$s" "$s" "$T/base.png" --out "$T/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z "$((s * 2))" "$((s * 2))" "$T/base.png" --out "$T/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$T/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
  ICON_XML="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$EXE</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  $ICON_XML
</dict>
</plist>
PLIST

# Подпись «ad hoc» (без Apple Developer ID): нужна, чтобы бинарь arm64 вообще запускался.
# Gatekeeper может потребовать отдельного подтверждения (см. README).
codesign --force --deep --sign - "$APP"
plutil -lint "$APP/Contents/Info.plist"
test -x "$APP/Contents/MacOS/$EXE"
codesign --verify --deep --strict "$APP"

# DMG: приложение + ярлык на /Applications для перетаскивания
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -format UDZO "$WORK/ispcheck.dmg" >/dev/null
hdiutil verify "$WORK/ispcheck.dmg" >/dev/null
# Replace the previous bundle only after verifying the new image.
rm -rf "$OUT/$APP_NAME.app"
mv "$APP" "$OUT/$APP_NAME.app"
mv -f "$WORK/ispcheck.dmg" "$DMG"
echo "$DMG"
