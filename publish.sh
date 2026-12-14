#!/bin/bash
# Публикует ScreenShelf на GitHub (публичный репозиторий).
# Первый запуск создаёт репозиторий, следующие — просто отправляют изменения.
set -e
cd "$(dirname "$0")"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"

if ! command -v gh >/dev/null 2>&1; then
    if command -v brew >/dev/null 2>&1; then
        echo "▸ Ставлю GitHub CLI через Homebrew..."
        brew install gh
    else
        echo "✗ Нет GitHub CLI (gh). Поставь его: https://cli.github.com — и запусти скрипт ещё раз."
        exit 1
    fi
fi

if ! gh auth status >/dev/null 2>&1; then
    echo "▸ Вход в GitHub (откроется браузер)..."
    gh auth login --web --git-protocol https
fi

# Подпись коммитов: твой профиль GitHub со скрытой почтой (настоящая не светится).
if ! git config --global user.email 2>/dev/null | grep -q "users.noreply.github.com"; then
    LOGIN="$(gh api user --jq .login)"
    ID="$(gh api user --jq .id)"
    git config --global user.name "$LOGIN"
    git config --global user.email "$ID+$LOGIN@users.noreply.github.com"
    echo "▸ Подпись коммитов: $LOGIN"
fi

if [ ! -d .git ]; then
    echo "▸ Создаю git-репозиторий..."
    git init -b main
fi

git add -A
if git diff --cached --quiet; then
    echo "▸ Новых изменений нет"
else
    git commit -m "${1:-Обновление ScreenShelf}"
fi

if git remote get-url origin >/dev/null 2>&1; then
    echo "▸ Отправляю изменения..."
    git push
else
    echo "▸ Создаю публичный репозиторий ScreenShelf..."
    gh repo create ScreenShelf --public \
        --description "macOS menu-bar app: smart screenshot names + floating Liquid Glass shelf" \
        --source=. --push
fi

echo "✓ Готово: $(gh repo view --json url -q .url)"
