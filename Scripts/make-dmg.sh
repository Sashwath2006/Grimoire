#!/bin/bash
#
# make-dmg.sh — builds Grimoire.app and packages it into a shareable DMG.
#
# Produces:  dist/Grimoire-<version>.dmg
#
# Requires only Xcode command line tools. No third-party tooling.
#
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

APP_NAME="Grimoire"
BUNDLE_ID="com.coretopia.grimoire"
VERSION="${1:-1.0.0}"
MIN_MACOS="14.0"

BUILD="$ROOT/dist/build"
APP="$BUILD/$APP_NAME.app"
STAGE="$ROOT/dist/stage"
DMG="$ROOT/dist/$APP_NAME-$VERSION.dmg"

echo "==> Cleaning"
rm -rf "$ROOT/dist"
mkdir -p "$BUILD" "$STAGE"

echo "==> Building release binary"
swift build -c release --product "$APP_NAME"
BIN="$(swift build -c release --show-bin-path)/$APP_NAME"
test -x "$BIN" || { echo "release binary missing"; exit 1; }

echo "==> Assembling $APP_NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
chmod +x "$APP/Contents/MacOS/$APP_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><true/>
  <key>NSHumanReadableCopyright</key><string>Grimoire</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>PDF Document</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

echo "==> Generating icon"
ICON_PNG="$BUILD/AppIcon.png"
ICONSET="$BUILD/AppIcon.iconset"
swift "$ROOT/Scripts/make-icon.swift" "$ICON_PNG" >/dev/null
mkdir -p "$ICONSET"
for s in 16 32 64 128 256 512; do
  sips -z $s $s "$ICON_PNG" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null 2>&1
  d=$((s*2))
  sips -z $d $d "$ICON_PNG" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null 2>&1
done
mv "$ICONSET/icon_64x64.png" "$ICONSET/icon_32x32@2x.png" 2>/dev/null || true
rm -f "$ICONSET/icon_64x64@2x.png"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - --timestamp=none "$APP"
codesign --verify --verbose=1 "$APP" 2>&1 | sed 's/^/    /'

echo "==> Staging DMG contents"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/READ ME FIRST.txt" <<TXT
Grimoire $VERSION
====================

INSTALL
  Drag Grimoire.app onto the Applications folder.

FIRST LAUNCH (important)
  This build is not notarized by Apple, so macOS will refuse to open it
  on a normal double-click.

  Right-click (or Control-click) Grimoire.app -> Open -> Open.
  You only need to do this once.

  If macOS still says the app "is damaged", open Terminal and run:
      xattr -cr /Applications/Grimoire.app

REQUIREMENTS
  macOS $MIN_MACOS or later.

OPTIONAL
  The "Normalize PDF" feature repairs PDFs with broken font encodings.
  It needs Ghostscript:
      brew install ghostscript
  Without it the feature simply stays disabled; everything else works.
TXT

echo "==> Creating DMG"
# macOS 26+ deprecates `hdiutil create`. Prefer the modern tool, fall back
# cleanly on older systems where `diskutil image` does not exist.
if diskutil image create from --help >/dev/null 2>&1; then
  diskutil image create from \
    --format UDZO \
    --volumeName "$APP_NAME" \
    "$STAGE" "$DMG" >/dev/null
else
  hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGE" \
    -ov -format UDZO \
    "$DMG" >/dev/null
fi

rm -rf "$STAGE"

echo
echo "==> Done"
printf '    %s\n' "$DMG"
printf '    size:   %s\n' "$(du -h "$DMG" | cut -f1)"
printf '    sha256: %s\n' "$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
