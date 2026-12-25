#!/bin/bash
# Builds "ScreenShelf Test", a copy to try next to the installed app.
# It has its own identifier, data and screenshots, all in one folder: build/ScreenShelf Test.
#   bash Support/test-build.sh [folder with demo pictures for its history]
set -euo pipefail
cd "$(dirname "$0")/.."
FOLDER="$(pwd)/build/ScreenShelf Test"
APP="$FOLDER/ScreenShelf Test.app"
ID="com.daniil.screenshelf.test"

swift build -c release
if pgrep -f "$APP/Contents/MacOS/" >/dev/null; then
    echo "✗ ScreenShelf Test is running. Quit it first."
    exit 1
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$FOLDER/Data" "$FOLDER/Screenshots"
cp "$(swift build -c release --show-bin-path)/ScreenShelf" "$APP/Contents/MacOS/ScreenShelf"
cp Support/Info.plist "$APP/Contents/Info.plist"
[ ! -f build/AppIcon.icns ] || cp build/AppIcon.icns "$APP/Contents/Resources/"
/usr/libexec/PlistBuddy \
    -c "Set :CFBundleIdentifier $ID" -c "Set :CFBundleName ScreenShelf Test" -c "Set :CFBundleDisplayName ScreenShelf Test" \
    -c "Delete :NSServices" -c "Add :ScreenShelfTestFolder string $FOLDER" "$APP/Contents/Info.plist"
SIGN_ID="ScreenShelf Signing"
security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGN_ID\"" || SIGN_ID="-"
codesign --force --options runtime --sign "$SIGN_ID" "$APP"

# Demo history, so that scrolling can be tried right away.
if [ -n "${1:-}" ] && [ ! -f "$FOLDER/Data/history.json" ]; then
    python3 - "$1" "$FOLDER" <<'PY'
import datetime, glob, json, os, shutil, sys, uuid
from urllib.parse import quote
demo, folder = sys.argv[1:]
items = []
now = datetime.datetime.now(datetime.timezone.utc)
for i, path in enumerate(sorted(glob.glob(demo + "/*.png"))):
    copy = f"{folder}/Screenshots/preview-Demo-{i + 1}.png"
    shutil.copyfile(path, copy)
    date = (now - datetime.timedelta(hours=3 * i + 1)).strftime("%Y-%m-%dT%H:%M:%SZ")
    items.append(dict(id=str(uuid.uuid4()).upper(), originalName=f"Demo {i + 1}.png", currentURL="file://" + quote(copy),
                      category="Прочее", app="preview", date=date, isVideo=False, failed=False))
json.dump(items, open(folder + "/Data/history.json", "w"), ensure_ascii=False)
PY
fi
echo "✓ Done: $APP"
