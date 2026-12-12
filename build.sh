#!/bin/bash
# Builds Glance.app (arm64) and optionally a DMG.
#
#   bash build.sh                      build/Glance.app
#   bash build.sh run                  ...and launch it
#   bash build.sh --dmg                ...and build/Glance-<version>.dmg
#   bash build.sh --version 1.2.0 --dmg
#
# Version defaults to the contents of the VERSION file (or 1.0.0).
#
# Optional environment:
#   SIGN_IDENTITY   codesign identity, e.g. "Developer ID Application: Name (TEAMID)".
#                   Defaults to ad-hoc ("-"), which works locally but isn't notarizable.
#   NOTARY_PROFILE  notarytool keychain profile; if set (with a Developer ID identity),
#                   the DMG is notarized and stapled.
set -euo pipefail
cd "$(dirname "$0")"

VERSION=""
MAKE_DMG=0
RUN=0
while [ $# -gt 0 ]; do
    case "$1" in
        --version|-v)
            [ $# -ge 2 ] || { echo "error: $1 needs a value" >&2; exit 1; }
            VERSION="${2#v}"; shift 2 ;;
        --dmg) MAKE_DMG=1; shift ;;
        run) RUN=1; shift ;;
        *) echo "error: unknown option '$1'" >&2; exit 1 ;;
    esac
done
if [ -z "$VERSION" ]; then
    if [ -f VERSION ]; then VERSION="$(tr -d '[:space:]' < VERSION)"; else VERSION="1.0.0"; fi
fi
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || date +%Y%m%d%H%M)"
IDENTITY="${SIGN_IDENTITY:--}"

APP="build/Glance.app"
echo "==> Building Glance $VERSION ($BUILD_NUMBER)"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Glance"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Glance"
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
    echo "warning: Resources/AppIcon.icns not found (run tools/make_icon.py)"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Glance</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>com.example.Glance</string>
    <key>CFBundleName</key><string>Glance</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSUIElement</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

echo "==> Signing (${IDENTITY})"
if [ "$IDENTITY" = "-" ]; then
    codesign --force --deep --sign - "$APP"
else
    codesign --force --deep --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
echo "Built $APP"

if [ "$MAKE_DMG" = 1 ]; then
    DMG="build/Glance-$VERSION.dmg"
    STAGE="$(mktemp -d)"
    trap 'rm -rf "$STAGE"' EXIT
    cp -R "$APP" "$STAGE/"
    rm -f "$DMG"

    echo "==> Creating $DMG"
    MADE=0
    if command -v create-dmg >/dev/null 2>&1; then
        # Nicer layout (drag-to-Applications arrow position) when create-dmg is installed: brew install create-dmg
        if create-dmg --volname "Glance" --volicon Resources/AppIcon.icns \
            --window-pos 200 120 --window-size 540 340 --icon-size 100 \
            --icon "Glance.app" 140 160 --hide-extension "Glance.app" \
            --app-drop-link 400 160 "$DMG" "$STAGE" >/dev/null 2>&1; then
            MADE=1
        else
            echo "create-dmg failed; falling back to hdiutil"
            rm -f "$DMG"
        fi
    fi
    if [ "$MADE" = 0 ]; then
        ln -s /Applications "$STAGE/Applications"
        hdiutil create -volname "Glance" -srcfolder "$STAGE" -fs HFS+ \
            -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
    fi

    if [ "$IDENTITY" != "-" ]; then
        codesign --force --timestamp --sign "$IDENTITY" "$DMG"
        if [ -n "${NOTARY_PROFILE:-}" ]; then
            echo "==> Notarizing (this can take a few minutes)"
            xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
            xcrun stapler staple "$DMG"
        fi
    fi
    echo "Built $DMG ($(du -h "$DMG" | cut -f1))"
fi

if [ "$RUN" = 1 ]; then open "$APP"; fi
