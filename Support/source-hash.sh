#!/bin/bash
# One line that changes when anything the app is built from changes. build.sh saves it in local builds,
# so they can tell whether they still match the code. Tests and documents don't count.
set -euo pipefail
cd "$(dirname "$0")/.."
{
    find Sources Support -type f ! -name .DS_Store ! -name "test*.sh" -print0
    printf '%s\0' Package.swift build.sh ScreenShelf-icon.png
} | LC_ALL=C sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d' ' -f1
