#!/bin/bash
# Выпуск новой версии для друзей:
#   номер версии +0.1 → сборка → код на GitHub → ScreenShelf.zip в Releases.
#   ./release.sh "Что нового"
set -e
cd "$(dirname "$0")"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

PLIST="Support/Info.plist"
NOTES="${1:-Обновление ScreenShelf}"

CURRENT="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
if gh release view "v$CURRENT" >/dev/null 2>&1; then
    MAJOR="${CURRENT%%.*}"
    MINOR="${CURRENT#*.}"; MINOR="${MINOR%%.*}"
    VERSION="$MAJOR.$((MINOR + 1))"
else
    VERSION="$CURRENT"
fi
BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILD + 1))" "$PLIST"
echo "▸ Версия $VERSION"

bash build.sh --release
bash publish.sh "Версия $VERSION: $NOTES"

echo "▸ Публикую релиз..."
gh release create "v$VERSION" dist/ScreenShelf.zip --title "ScreenShelf $VERSION" --notes "$NOTES"
echo "✓ Выпущена версия $VERSION"
