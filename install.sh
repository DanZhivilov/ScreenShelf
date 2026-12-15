#!/bin/bash
# Установка ScreenShelf одной строкой:
#   curl -fsSL https://raw.githubusercontent.com/ZhivilovDaniil/ScreenShelf/main/install.sh | bash
set -e
REPO="ZhivilovDaniil/ScreenShelf"

echo "▸ Проверяю Mac..."
if [ "$(uname -m)" != "arm64" ]; then
    echo "✗ Нужен Mac на Apple Silicon (M1–M5)."
    exit 1
fi
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
if [ "$MAJOR" -lt 26 ]; then
    echo "✗ Нужна macOS 26 или новее (у тебя $(sw_vers -productVersion))."
    exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "▸ Скачиваю последнюю версию..."
curl -fsSL "https://github.com/$REPO/releases/latest/download/ScreenShelf.zip" -o "$TMP/ScreenShelf.zip"
ditto -x -k "$TMP/ScreenShelf.zip" "$TMP"
APP="$(find "$TMP" -maxdepth 3 -name ScreenShelf.app -type d | head -1)"
if [ -z "$APP" ]; then
    echo "✗ В архиве нет приложения. Напиши автору."
    exit 1
fi

if [ -w /Applications ]; then DEST_DIR="/Applications"; else DEST_DIR="$HOME/Applications"; mkdir -p "$DEST_DIR"; fi
DEST="$DEST_DIR/ScreenShelf.app"

# Не затирать сборку разработчика (с меню «Разработка»).
if [ -d "$DEST" ] && /usr/libexec/PlistBuddy -c "Print :ScreenShelfProject" "$DEST/Contents/Info.plist" >/dev/null 2>&1; then
    if [ "${SCREENSHELF_FORCE:-}" != "1" ]; then
        echo "✗ Здесь стоит версия разработчика ScreenShelf — не трогаю её."
        echo "  Чтобы всё равно заменить: SCREENSHELF_FORCE=1 и та же команда."
        exit 1
    fi
fi

echo "▸ Устанавливаю в $DEST_DIR..."
pkill -x ScreenShelf 2>/dev/null || true
rm -rf "$DEST"
ditto "$APP" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

open "$DEST"
echo "✓ Готово! Значок ScreenShelf (буква S на полочке) — справа в строке меню."
echo "  Дальше обновления приходят сами."
