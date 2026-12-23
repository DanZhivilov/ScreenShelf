#!/bin/bash
# Сборка и установка ScreenShelf без Xcode.
#   ./build.sh        — собрать и установить в «Программы»
#   ./build.sh --run  — собрать, установить и перезапустить
#   ./build.sh --release — собрать dist/ScreenShelf.zip для друзей
set -euo pipefail
cd "$(dirname "$0")"
PROJECT="$(pwd)"
APP="build/ScreenShelf.app"

echo "▸ Компиляция..."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/ScreenShelf"

echo "▸ Сборка .app..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ScreenShelf"
cp Support/Info.plist "$APP/Contents/Info.plist"
if [ "${1:-}" != "--release" ]; then
    # Только у разработчика: меню «Разработка», кнопка «Обновить», журнал.
    /usr/libexec/PlistBuddy -c "Add :ScreenShelfProject string $PROJECT" "$APP/Contents/Info.plist"
fi
/usr/libexec/PlistBuddy -c "Add :ScreenShelfBuilt string $(date '+%d.%m-%H:%M')" "$APP/Contents/Info.plist"

if [ ! -f build/AppIcon.icns ] || [ ScreenShelf-icon.png -nt build/AppIcon.icns ]; then
    echo "▸ Иконка..."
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
# Названия пунктов «Службы» в Finder на двух языках (до подписи: потом менять .app нельзя).
cp -R Support/ru.lproj Support/en.lproj "$APP/Contents/Resources/"

echo "▸ Подпись..."
# Постоянный сертификат (создаётся один раз: ./setup-signing.sh).
# С ним macOS не спрашивает доступ к папке заново после каждого обновления.
SIGN_ID="ScreenShelf Signing"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGN_ID\""; then
    codesign --force --sign "$SIGN_ID" "$APP"
elif [ "${1:-}" = "--release" ]; then
    echo "✗ Нет сертификата «${SIGN_ID}». Запусти один раз: ./setup-signing.sh"
    exit 1
else
    echo "  (нет сертификата «${SIGN_ID}» — подписываю временно; запусти ./setup-signing.sh)"
    codesign --force --sign - "$APP"
fi

if [ "${1:-}" = "--release" ]; then
    echo "▸ Упаковка версии для друзей..."
    STAGE="dist/ScreenShelf"
    rm -rf dist
    mkdir -p "$STAGE"
    ditto "$APP" "$STAGE/ScreenShelf.app"
    cp "Support/Как установить.txt" "$STAGE/"
    ditto -c -k --keepParent "$STAGE" dist/ScreenShelf.zip
    rm -rf "$STAGE"
    echo "✓ Готово: $PROJECT/dist/ScreenShelf.zip"
    exit 0
fi

if [ -w /Applications ]; then
    DEST_DIR="/Applications"
else
    DEST_DIR="$HOME/Applications"
    mkdir -p "$DEST_DIR"
fi
DEST="$DEST_DIR/ScreenShelf.app"
echo "▸ Установка в $DEST..."
rm -rf "$DEST"
ditto "$APP" "$DEST"

echo "✓ Готово: $DEST"

if [ "${1:-}" = "--run" ]; then
    pkill -x ScreenShelf 2>/dev/null || true
    sleep 0.5
    open "$DEST"
    echo "✓ Запущено — дальше обновляй через меню значка → «Обновить ScreenShelf»"
fi
