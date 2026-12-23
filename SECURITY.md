# Security

## Supported versions

Only the [latest release](https://github.com/DanZhivilov/ScreenShelf/releases/latest) gets security fixes.

## Reporting a vulnerability

Please don't open a public issue. Use [Report a vulnerability](https://github.com/DanZhivilov/ScreenShelf/security/advisories/new) to send a private report with the ScreenShelf and macOS versions and the steps to reproduce.

## How releases are protected

- Every release is signed with the same certificate and uses the hardened runtime.
- The installer and the built-in updater reject a build with a different signature.
- Downloads come only from this repository's GitHub Releases over HTTPS.

ScreenShelf isn't notarized by Apple yet.

To check an installed copy yourself:

```bash
codesign --verify --deep --strict -R '=identifier "com.daniil.screenshelf" and certificate leaf = H"66850A76B82AE6F03E593B38D079F2FA03E3A542"' /Applications/ScreenShelf.app && echo OK
```
