#!/bin/bash
# Диагностика ScreenShelf. Результат — в diag.txt рядом.
cd "$(dirname "$0")"
{
  echo "=== $(date) ==="
  echo "--- процесс";        pgrep -lx ScreenShelf || echo "НЕ ЗАПУЩЕН"
  echo "--- location";       defaults read com.apple.screencapture location 2>&1
  echo "--- show-thumbnail"; defaults read com.apple.screencapture show-thumbnail 2>&1
  echo "--- screensshots";   ls -lt ~/Documents/screensshots 2>&1 | head -10
  echo "--- Desktop";        ls -lt ~/Desktop 2>&1 | head -6
  echo "--- debug.log";      tail -60 debug.log 2>&1
} > diag.txt 2>&1
echo "Готово — напиши в чат «готово»"
