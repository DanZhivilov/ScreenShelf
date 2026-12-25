#!/bin/bash
# Runs all tests and checks that they didn't touch the data of the installed ScreenShelf.
#   bash Support/test.sh [arguments for swift test]
set -uo pipefail
cd "$(dirname "$0")/.."

# Names, sizes and contents of everything the real app owns, plus macOS screenshot settings.
snapshot() {
    local support="$HOME/Library/Application Support"
    ls -A "$support" 2>/dev/null
    find "$support/ScreenShelf" -type f -exec shasum {} + 2>/dev/null | sort
    defaults export com.daniil.screenshelf - 2>/dev/null
    for key in location location-screenshot location-screenrecording target target-screenshot; do
        echo "$key: $(defaults read com.apple.screencapture "$key" 2>/dev/null)"
    done
}

before="$(snapshot)"
swift test "$@"
result=$?
after="$(snapshot)"

if [ "$before" != "$after" ]; then
    echo "✗ ScreenShelf data changed during the tests:"
    diff <(echo "$before") <(echo "$after")
    echo "  If you took a screenshot meanwhile, run this again."
    exit 1
fi
echo "✓ The data of the installed app is untouched"
exit $result
