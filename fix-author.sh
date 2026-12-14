#!/bin/bash
# Один раз: переподписывает ВСЕ прошлые коммиты твоим профилем GitHub
# (со скрытой почтой) и отправляет на GitHub. Даты коммитов сохраняются.
set -e
cd "$(dirname "$0")"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

LOGIN="$(gh api user --jq .login)"
ID="$(gh api user --jq .id)"
EMAIL="$ID+$LOGIN@users.noreply.github.com"

git config --global user.name "$LOGIN"
git config --global user.email "$EMAIL"
echo "▸ Подпись: $LOGIN <$EMAIL>"

# Несохранённые изменения — сначала в коммит.
git add -A
git diff --cached --quiet || git commit -q -m "Обновление ScreenShelf"

echo "▸ Переподписываю все коммиты..."
export AUTHOR="$LOGIN <$EMAIL>"
GIT_EDITOR=true git rebase -q --root --exec 'git commit -q --amend --no-edit --no-verify --author="$AUTHOR"'

echo "▸ Отправляю на GitHub..."
git push --force-with-lease -q

echo "✓ Готово. Коммиты теперь подписаны: $LOGIN"
git log -3 --format='  %h  %an  %s'
