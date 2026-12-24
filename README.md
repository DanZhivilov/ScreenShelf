<div align="center">

<img src="ScreenShelf-icon.png" width="112" alt="ScreenShelf icon">

# ScreenShelf

**Your Mac screenshots, named and within reach.**

[![Latest release](https://img.shields.io/github/v/release/DanZhivilov/ScreenShelf?label=release)](https://github.com/DanZhivilov/ScreenShelf/releases/latest)
![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-M1%20or%20later-black)

[Install](#install) · [Features](#features) · [Privacy](#privacy-and-security) · [FAQ](#faq)

<img src="docs/images/shelf.png" width="660" alt="The ScreenShelf shelf in the corner of the screen with five named screenshots">

</div>

Take a screenshot as usual. ScreenShelf reads the text in it, gives the file a real name and puts it on a small shelf in the corner, ready to drag into any app.

`Screenshot 2026-12-24 at 10.12.00 AM.png` → `notes-lemon-pasta-recipe-black.png`

## Install

You need a **Mac with Apple silicon (M1 or later)** and **macOS 26 or later**.

Open Terminal, paste this line and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/DanZhivilov/ScreenShelf/main/install.sh | bash
```

The [installer](install.sh) downloads the latest release, verifies its signature, copies ScreenShelf to Applications and opens it. It never asks for your password.

<details>
<summary><b>Install manually</b></summary>

1. Download **ScreenShelf.zip** from the [latest release](https://github.com/DanZhivilov/ScreenShelf/releases/latest) and unzip it.
2. Drag **ScreenShelf** to Applications and open it.
3. macOS will say it can't verify the developer, because the app isn't notarized by Apple yet. Click **Done**, then go to **System Settings → Privacy & Security** and click **Open Anyway**.

</details>

On first launch, keep your current screenshots folder or pick another one, and allow access if macOS asks. Then press <kbd>⌘</kbd><kbd>⇧</kbd><kbd>4</kbd> and try it.

## Features

- **Meaningful names.** Built from the text on the screenshot and the app you took it in.
- **The shelf.** Drag, copy, rename, pin or delete a screenshot right after taking it. Select several to move them together.
- **Hide private info.** Blur card numbers, phones, emails, amounts and tokens in one click.
- **Editor.** Arrows, frames, text, crop, blur and backgrounds. Edits stay changeable and the original is kept.
- **Search.** Find any screenshot by its name, app or the text on it.
- **Copy and translate text.** Get the text, links and QR codes out of a screenshot.
- **Keep on top.** Float a screenshot above other windows while you work.
- **Screen recordings.** Named too, and easy to turn into a GIF.
- **Light.** Reacts to file system events instead of polling, so it uses no CPU when idle.
- **English and Russian.** Switch any time in Settings → General.

| History | Editor |
|---|---|
| ![History window with a grid of named screenshots](docs/images/history.png) | ![Editor with a customer phone number hidden](docs/images/editor.png) |

## Shortcuts

| Action | Result |
|---|---|
| <kbd>⌘</kbd><kbd>⇧</kbd><kbd>3</kbd> / <kbd>4</kbd> / <kbd>5</kbd> | Take a screenshot or recording; the shelf appears |
| <kbd>⌥</kbd><kbd>⇧</kbd><kbd>S</kbd> | Show or hide the shelf |
| <kbd>⌥</kbd><kbd>⇧</kbd><kbd>C</kbd> | Copy the latest screenshot (turn on in Settings) |
| Click the image / the name | Select / rename |
| Double-click | Open |
| Right-click | All actions |
| Drag the top-left corner | Resize the shelf |

## Privacy and security

- **Your screenshots stay on your Mac.** Text recognition and translation run on the device with Apple frameworks.
- **No account, analytics or ads.**
- **One network request:** ScreenShelf asks GitHub for the latest version once a day. You can turn this off in Settings. Updates are downloaded from GitHub only when you choose to install them.
- **Private data stays out of file names.** Card numbers, phones, emails, amounts and tokens are filtered out. Detection is automatic and can miss something, so check before you share.
- **Updates are verified.** An update is installed only if it's signed with the same certificate as your current version.
- **No third-party code.** Only Apple frameworks.

Found a vulnerability? See [SECURITY.md](SECURITY.md).

## FAQ

**Why does macOS warn me when I install manually?**
The app is signed, but not notarized by Apple yet. The Terminal installer checks the signature for you.

**Where are my screenshots?**
In the same folder where macOS saves them. To change it, open ScreenShelf Settings → General → Choose Folder, or press <kbd>⌘</kbd><kbd>⇧</kbd><kbd>5</kbd> → Options → Save to. ScreenShelf follows the change right away.

**Does it work if my Mac isn't in English?**
Yes. Screenshots are recognized in any macOS language, and text is read in more than 20 languages. The app itself is in English and Russian.

**Can I get the original name back?**
Yes. Right-click the screenshot → Restore Original Name.

**How do I uninstall it?**
Quit ScreenShelf from the menu bar and move it from Applications to the Trash. Your screenshots stay where they are. The history and backups of edited originals are in `~/Library/Application Support/ScreenShelf`.

## Build from source

You need the Command Line Tools (`xcode-select --install`), not the full Xcode.

```bash
git clone https://github.com/DanZhivilov/ScreenShelf.git
cd ScreenShelf
swift test
bash build.sh --run
```

ScreenShelf is a Swift package built with SwiftUI, AppKit and Vision.

## Feedback

Found a bug or have an idea? [Open an issue](https://github.com/DanZhivilov/ScreenShelf/issues/new/choose). Please hide anything private in screenshots you attach.
