#!/bin/bash
# Packs a built ScreenShelf.app into a DMG with a drag-to-Applications window.
#   bash Support/dmg/make-dmg.sh path/to/ScreenShelf.app dist/ScreenShelf.dmg
# Doesn't open any windows. The first run downloads a small Python package that writes the window layout.
#
# The DMG itself is not signed on purpose: macOS opens an unsigned disk image without questions,
# but blocks one signed with a certificate that isn't from Apple. The app inside is signed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="${1:?Path to ScreenShelf.app}"
OUT="${2:?Path to the DMG}"
VOLUME="ScreenShelf"
TOOLS="$HERE/../../build/dmg-tools"

[ -d "$APP" ] || { echo "✗ No app at $APP"; exit 1; }

if ! "$TOOLS/bin/python" -c "import ds_store" 2>/dev/null; then
    echo "▸ Getting the layout tool..."
    rm -rf "$TOOLS"
    python3 -m venv "$TOOLS"
    "$TOOLS/bin/pip" install -q --disable-pip-version-check ds_store==1.3.4 mac_alias==2.2.4
fi

TMP="$(mktemp -d)"
DISK="$TMP/disk"
MOUNTED=""
cleanup() {
    [ -z "$MOUNTED" ] || hdiutil detach "$DISK" -force -quiet || true
    rm -rf "$TMP"
}
trap cleanup EXIT

echo "▸ Preparing the DMG..."
mkdir -p "$TMP/root/.background" "$DISK" "$(dirname "$OUT")"
ditto "$APP" "$TMP/root/ScreenShelf.app"
ln -s /Applications "$TMP/root/Applications"
tiffutil -cathidpicheck "$HERE/background.png" "$HERE/background@2x.png" \
    -out "$TMP/root/.background/background.tiff" >/dev/null 2>&1
hdiutil create -quiet -volname "$VOLUME" -srcfolder "$TMP/root" -fs HFS+ -format UDRW "$TMP/rw.dmg"
hdiutil attach "$TMP/rw.dmg" -readwrite -noverify -noautoopen -nobrowse -mountpoint "$DISK" >/dev/null 2>&1
MOUNTED=1

"$TOOLS/bin/python" "$HERE/layout.py" "$DISK"
rm -rf "$DISK/.fseventsd" "$DISK/.Trashes"
sync
for _ in 1 2 3 4 5; do hdiutil detach "$DISK" -quiet && { MOUNTED=""; break; }; sleep 1; done
[ -z "$MOUNTED" ] || { echo "✗ The disk is busy. Try again."; exit 1; }

echo "▸ Compressing..."
rm -f "$OUT"
hdiutil convert "$TMP/rw.dmg" -quiet -format UDZO -imagekey zlib-level=9 -o "$OUT"
hdiutil verify -quiet "$OUT"
echo "✓ Done: $OUT"
