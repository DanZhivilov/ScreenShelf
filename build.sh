#!/bin/bash
# Builds and installs ScreenShelf without Xcode.
#   ./build.sh        — build and install to Applications
#   ./build.sh --run  — build, install and relaunch
#   ./build.sh --staged PATH — build and put a copy at PATH. The app replaces itself with it after it quits
#   ./build.sh --release — package dist/ScreenShelf.dmg and dist/ScreenShelf.zip
set -euo pipefail
cd "$(dirname "$0")"
PROJECT="$(pwd)"
# Spotlight doesn't look into .noindex, so macOS doesn't learn about this copy from it.
APP="build/app.noindex/ScreenShelf.app"

# Two registered copies are two sets of items in Finder Services, or a wrong copy that answers them.
# The files stay, only the entry of this copy in Launch Services goes away.
forget_copy() {
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PROJECT/$1" >/dev/null 2>&1 || true
}

# Before compiling: what is changed meanwhile isn't in this build.
SOURCES="$(bash Support/source-hash.sh)"

echo "▸ Compiling..."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/ScreenShelf"

echo "▸ Assembling the app..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ScreenShelf"
# Drop debug symbols: they contain absolute paths of the build machine.
strip -S -x "$APP/Contents/MacOS/ScreenShelf"
cp Support/Info.plist "$APP/Contents/Info.plist"
if [ "${1:-}" != "--release" ]; then
    # Local builds only: developer menu and debug log.
    /usr/libexec/PlistBuddy -c "Add :ScreenShelfProject string $PROJECT" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :ScreenShelfSources string $SOURCES" "$APP/Contents/Info.plist"
fi
/usr/libexec/PlistBuddy -c "Add :ScreenShelfBuilt string $(date '+%d.%m-%H:%M')" "$APP/Contents/Info.plist"

if [ ! -f build/AppIcon.icns ] || [ ScreenShelf-icon.png -nt build/AppIcon.icns ]; then
    echo "▸ Icon..."
    ICONSET="build/AppIcon.iconset"
    rm -rf "$ICONSET"; mkdir -p "$ICONSET"
    for s in 16 32 128 256 512; do
        sips -z $s $s ScreenShelf-icon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
        d=$((s * 2))
        sips -z $d $d ScreenShelf-icon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Localized Finder Services titles. Must be copied before signing.
cp -R Support/ru.lproj Support/en.lproj "$APP/Contents/Resources/"

echo "▸ Signing..."
# A stable certificate keeps folder permissions across updates.
SIGN_ID="ScreenShelf Signing"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGN_ID\""; then
    codesign --force --options runtime --sign "$SIGN_ID" "$APP"
elif [ "${1:-}" = "--release" ]; then
    echo "✗ Certificate '$SIGN_ID' not found. Releases can only be built by the maintainer."
    exit 1
else
    echo "  (no '$SIGN_ID' certificate, using an ad-hoc signature)"
    codesign --force --options runtime --sign - "$APP"
fi

if [ "${1:-}" = "--release" ]; then
    echo "▸ Packaging the release..."
    if LC_ALL=C grep -rqa "$HOME" "$APP"; then
        echo "✗ The app contains paths from this Mac. Release stopped."
        exit 1
    fi
    codesign --verify --deep --strict "$APP"
    STAGE="dist/ScreenShelf"
    # Earlier builds are kept in dist/old, named by version, build number and time.
    mkdir -p dist/old
    for OLD in dist/ScreenShelf.dmg dist/ScreenShelf.zip; do
        [ -f "$OLD" ] || continue
        INFO="$(unzip -p dist/ScreenShelf.zip ScreenShelf/ScreenShelf.app/Contents/Info.plist 2>/dev/null || true)"
        [ -z "$INFO" ] || NAME="$(plutil -extract CFBundleShortVersionString raw - <<<"$INFO")-$(plutil -extract CFBundleVersion raw - <<<"$INFO")"
        mv -n "$OLD" "dist/old/ScreenShelf-${NAME:-unknown}-$(stat -f %Sm -t %Y%m%d-%H%M%S "$OLD").${OLD##*.}"
    done
    rm -rf "$STAGE"
    mkdir -p "$STAGE"
    ditto "$APP" "$STAGE/ScreenShelf.app"
    cp "Support/How to install.txt" "$STAGE/"
    ditto -c -k --keepParent "$STAGE" dist/ScreenShelf.zip
    rm -rf "$STAGE"
    # The DMG is for people. The zip stays: install.sh and the updater download it by name.
    bash Support/dmg/make-dmg.sh "$APP" dist/ScreenShelf.dmg
    forget_copy "$APP"
    forget_copy "$STAGE/ScreenShelf.app"
    echo "✓ Done: $PROJECT/dist/ScreenShelf.zip"
    exit 0
fi

if [ "${1:-}" = "--staged" ]; then
    rm -rf "${2:?Where to put the copy}"
    ditto "$APP" "$2"
    forget_copy "$APP"
    codesign --verify --deep --strict "$2"
    echo "✓ Done: $2"
    exit 0
fi

if [ -w /Applications ]; then
    DEST_DIR="/Applications"
else
    DEST_DIR="$HOME/Applications"
    mkdir -p "$DEST_DIR"
fi
DEST="$DEST_DIR/ScreenShelf.app"
echo "▸ Installing to $DEST..."
rm -rf "$DEST"
ditto "$APP" "$DEST"
forget_copy "$APP"

echo "✓ Done: $DEST"

if [ "${1:-}" = "--run" ]; then
    pkill -x ScreenShelf 2>/dev/null || true
    sleep 0.5
    open "$DEST"
    echo "✓ Launched"
fi
