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
no_space() { fail "There isn't enough disk space. Nothing was installed. Free up some space and try again."; }

# ditto that notices a full disk: by itself it prints an error but still reports success.
copy() {
    local errors
    errors="$(ditto "$@" 2>&1)" || { [[ "$errors" != *"No space left"* ]] || return 2; return 1; }
    [[ "$errors" != *"No space left"* ]] || return 2
}

is_genuine() {
    [ -x "$1/Contents/MacOS/ScreenShelf" ] && codesign --verify --deep --strict -R "$REQUIREMENT" "$1" 2>/dev/null
}

# Everything lives in a function, so a half-downloaded script does nothing.
main() {
    local version tmp app dest_dir dest status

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
        "https://github.com/$REPO/releases/latest/download/ScreenShelf.zip" -o "$tmp/ScreenShelf.zip" && status=0 || status=$?
    # 23: curl couldn't write the file.
    [ "$status" != 23 ] || no_space
    [ "$status" = 0 ] || fail "Download failed. Check your connection and try again."
    copy -x -k "$tmp/ScreenShelf.zip" "$tmp/unpacked" && status=0 || status=$?
    [ "$status" != 2 ] || no_space
    [ "$status" = 0 ] || fail "The archive is damaged. Try again."
    app="$(find "$tmp/unpacked" -maxdepth 3 -name ScreenShelf.app -type d | head -1)"
    [ -n "$app" ] || fail "The archive doesn't contain ScreenShelf."

    echo "▸ Verifying the signature..."
    is_genuine "$app" \
        || fail "The signature doesn't match, so nothing was installed. Please report this: https://github.com/$REPO/security"

    if [ -w /Applications ]; then dest_dir="/Applications"; else dest_dir="$HOME/Applications"; mkdir -p "$dest_dir"; fi
    dest="$dest_dir/ScreenShelf.app"

    # Don't overwrite a local developer build.
    if [ "${SCREENSHELF_FORCE:-}" != "1" ] &&
        /usr/libexec/PlistBuddy -c "Print :ScreenShelfProject" "$dest/Contents/Info.plist" >/dev/null 2>&1; then
        fail "A developer build is installed here. Set SCREENSHELF_FORCE=1 to replace it."
    fi

    echo "▸ Installing to $dest_dir..."
    # The installed version stays until the new copy is complete and checked.
    rm -rf "$dest.new" "$dest.old"
    copy "$app" "$dest.new" && status=0 || status=$?
    if [ "$status" != 0 ] || ! is_genuine "$dest.new"; then
        rm -rf "$dest.new"
        [ "$status" != 2 ] || no_space
        fail "Couldn't copy ScreenShelf to $dest_dir. Nothing was installed."
    fi
    pkill -x ScreenShelf 2>/dev/null || true
    # The files of a running app must not change.
    for _ in $(seq 100); do pgrep -x ScreenShelf >/dev/null || break; sleep 0.1; done
    if pgrep -x ScreenShelf >/dev/null; then
        rm -rf "$dest.new"
        fail "ScreenShelf is still running, so nothing was installed. Quit it and try again."
    fi
    [ ! -e "$dest" ] || mv "$dest" "$dest.old"
    if ! mv "$dest.new" "$dest"; then
        [ ! -e "$dest.old" ] || mv "$dest.old" "$dest"
        fail "Couldn't replace ScreenShelf in $dest_dir. The old version is still there."
    fi
    rm -rf "$dest.old"
    # The signature was checked above, so the "unverified developer" prompt can be skipped.
    xattr -dr com.apple.quarantine "$dest" 2>/dev/null || true

    open "$dest"
    echo "✓ Done! Look for the ScreenShelf icon on the right side of the menu bar."
}

main "$@"
