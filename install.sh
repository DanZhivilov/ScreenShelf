#!/bin/bash
# ScreenShelf installer:
#   curl -fsSL https://raw.githubusercontent.com/DanZhivilov/ScreenShelf/main/install.sh | bash
#
# Downloads the latest release from GitHub, verifies its code signature,
# copies the app to Applications and opens it. It never asks for your password.
set -euo pipefail

REPO="DanZhivilov/ScreenShelf"
# Only a build signed with the ScreenShelf certificate is accepted.
REQUIREMENT='=identifier "com.daniil.screenshelf" and certificate leaf = H"66850A76B82AE6F03E593B38D079F2FA03E3A542"'

fail() { echo "✗ $*" >&2; exit 1; }

# Everything lives in a function, so a half-downloaded script does nothing.
main() {
    local version tmp app dest_dir dest

    echo "▸ Checking your Mac..."
    [ "$(uname -s)" = "Darwin" ] || fail "ScreenShelf runs on macOS only."
    # sysctl, not uname: a Terminal running under Rosetta reports x86_64.
    [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ] || fail "ScreenShelf needs a Mac with Apple silicon (M1 or later)."
    version="$(sw_vers -productVersion)"
    [ "${version%%.*}" -ge 26 ] || fail "ScreenShelf needs macOS 26 or later. This Mac has $version."

    tmp="$(mktemp -d)"
    trap "rm -rf '$tmp'" EXIT

    echo "▸ Downloading the latest version..."
    curl -fsSL --proto '=https' --proto-redir '=https' \
        "https://github.com/$REPO/releases/latest/download/ScreenShelf.zip" -o "$tmp/ScreenShelf.zip" \
        || fail "Download failed. Check your connection and try again."
    ditto -x -k "$tmp/ScreenShelf.zip" "$tmp/unpacked" || fail "The archive is damaged. Try again."
    app="$(find "$tmp/unpacked" -maxdepth 3 -name ScreenShelf.app -type d | head -1)"
    [ -n "$app" ] || fail "The archive doesn't contain ScreenShelf."

    echo "▸ Verifying the signature..."
    codesign --verify --deep --strict -R "$REQUIREMENT" "$app" 2>/dev/null \
        || fail "The signature doesn't match, so nothing was installed. Please report this: https://github.com/$REPO/security"

    if [ -w /Applications ]; then dest_dir="/Applications"; else dest_dir="$HOME/Applications"; mkdir -p "$dest_dir"; fi
    dest="$dest_dir/ScreenShelf.app"

    # Don't overwrite a local developer build.
    if [ "${SCREENSHELF_FORCE:-}" != "1" ] &&
        /usr/libexec/PlistBuddy -c "Print :ScreenShelfProject" "$dest/Contents/Info.plist" >/dev/null 2>&1; then
        fail "A developer build is installed here. Set SCREENSHELF_FORCE=1 to replace it."
    fi

    echo "▸ Installing to $dest_dir..."
    rm -rf "$dest.new"
    ditto "$app" "$dest.new"
    pkill -x ScreenShelf 2>/dev/null || true
    rm -rf "$dest"
    mv "$dest.new" "$dest"
    # The signature was checked above, so the "unverified developer" prompt can be skipped.
    xattr -dr com.apple.quarantine "$dest" 2>/dev/null || true

    open "$dest"
    echo "✓ Done! Look for the ScreenShelf icon on the right side of the menu bar."
}

main "$@"
