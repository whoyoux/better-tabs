#!/bin/zsh
# Builds "build/Better Tabs.app" for Apple Silicon.
#
# Usage: ./build.sh            build and sign
#        ./build.sh --install  also copy it to /Applications and launch it
#
# Environment:
#   VERSION        marketing version (default: latest git tag without "v", or 0.1.0)
#   BUILD_NUMBER   build number (default: number of git commits)
#   SIGN_IDENTITY  codesign identity, or "-" for ad-hoc (default: the best certificate in the keychain)
#   INSTALL_DIR    where --install puts the app (default: /Applications)
set -euo pipefail
cd "${0:A:h}"

NAME="Better Tabs"
EXECUTABLE=BetterTabs
BUNDLE_ID=dev.whxx.bettertabs
MINIMUM_MACOS=15.0 # also in Package.swift
APP="build/$NAME.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"

VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    # macOS ties the Accessibility permission to the signature. Developer ID comes first, because releases use it too:
    # then the permission also survives moving between a local build and a release.
    IDENTITIES=$(security find-identity -v -p codesigning)
    for kind in "Developer ID Application" "Apple Development"; do
        SIGN_IDENTITY=$(awk -v kind="\"$kind: " 'index($0, kind) { print $2; exit }' <<< "$IDENTITIES")
        [[ -z "$SIGN_IDENTITY" ]] || break
    done
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

echo "==> Building $NAME $VERSION ($BUILD_NUMBER)"
# Xcode 27.3 records the oldest supported macOS as the SDK version, and macOS then draws the app in the old style.
SDK_VERSION=$(xcrun --sdk macosx --show-sdk-version)
swift build -c release --arch arm64 --product "$EXECUTABLE" \
    -Xlinker -platform_version -Xlinker macos -Xlinker "$MINIMUM_MACOS" -Xlinker "$SDK_VERSION"
BIN_DIR=$(swift build -c release --arch arm64 --show-bin-path)
RECORDED=$(vtool -show-build "$BIN_DIR/$EXECUTABLE" | awk '$1 == "minos" || $1 == "sdk" { print $2 }' | xargs)
[[ "$RECORDED" == "$MINIMUM_MACOS $SDK_VERSION" ]] \
    || { echo "error: built for macOS and SDK $RECORDED instead of $MINIMUM_MACOS $SDK_VERSION" >&2; exit 1 }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"
cp assets/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>$EXECUTABLE</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string></array>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key><string>$MINIMUM_MACOS</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>© $(date +%Y) whoyoux. MIT License.</string>
</dict>
</plist>
PLIST
plutil -lint -s "$APP/Contents/Info.plist"

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "==> Signing ad-hoc. macOS will ask for the Accessibility permission again after every build."
    codesign --force --options runtime --sign - "$APP"
else
    echo "==> Signing with: ${kind:-$SIGN_IDENTITY}"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"
echo "==> Built $PWD/$APP ($(du -sh "$APP" | cut -f1 | tr -d ' '))"

if [[ "${1:-}" == "--install" ]]; then
    TARGET="$INSTALL_DIR/$NAME.app"
    if [[ -e "$TARGET" ]]; then
        # Only ever replace our own app, never something else with the same name.
        INSTALLED_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$TARGET/Contents/Info.plist" 2>/dev/null || true)
        if [[ "$INSTALLED_ID" != "$BUNDLE_ID" ]]; then
            echo "error: $TARGET is a different app (${INSTALLED_ID:-no bundle id}), not replacing it" >&2
            exit 1
        fi
        pkill -f "^$TARGET/Contents/MacOS/$EXECUTABLE" || true
        rm -rf "$TARGET"
    fi
    ditto "$APP" "$TARGET"
    open "$TARGET"
    echo "==> Installed $TARGET"
fi
