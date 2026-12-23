# ScreenShelf

<img src="ScreenShelf-icon.png" width="128" alt="ScreenShelf icon">

**A macOS menu-bar app that keeps your screenshots tidy.**

![Swift](https://img.shields.io/badge/Swift-F05138?logo=swift&logoColor=white) ![SwiftUI](https://img.shields.io/badge/SwiftUI-0D96F6?logo=swift&logoColor=white) ![Vision](https://img.shields.io/badge/Apple_Vision-000?logo=apple&logoColor=white) ![macOS 26](https://img.shields.io/badge/macOS_26+-000?logo=apple&logoColor=white)

- **Smart names.** Every new screenshot and screen recording gets a meaningful name from the text in the image and the app it was taken in: `vscode-migration-error.png` instead of `Screenshot 2026-12-14 at 21.58.41.png`.
- **Private by design.** Card numbers, phones, emails, amounts and tokens never end up in a file name. Text is recognized on-device and screenshots never leave your Mac. The only network call is a daily update check (can be turned off).
- **The shelf.** Right after a screenshot, a Liquid Glass shelf pops up in the corner: drag the shot into Telegram, copy, rename or trash it.
- **Multi-select.** Select several shots and drag or send them together.
- **Pin and undo.** Pin important shots to the top (they never get pushed out), undo a delete in one click.
- **Search and archive.** Find any shot by the text in it (personal data is never stored). Optionally move old unpinned shots into an archive folder — nothing is ever deleted.
- **Hide private info in one click.** Card numbers, phones, emails, amounts and tokens on a screenshot get blurred automatically, as regular editor edits you can adjust later.
- **Translate** the text on a screenshot with Apple's on-device translator.
- **Quiet mode.** Optionally, the shelf won't pop up over full-screen video or presentations.
- **Text and links.** Copy all the text from a screenshot, or open a link or QR code from it after a confirmation. All on-device.
- **Customizable.** Glass color (6 presets or any from the palette), opacity, auto-hide from 1 to 60 seconds, with live preview while settings are open.
- **Resizable.** Drag the top-left corner to make it wider and taller (up to 8 cards); double-click to reset.
- **Lightweight.** No background polling, only file-system events. 0% CPU and zero wake-ups when idle; the app is 1.4 MB.
- **English and Russian.** Switch the language in Settings → General; it changes instantly, no restart.
- **One-click updates** with release notes.

## Install

Requires an Apple Silicon Mac (M1–M5) and macOS 26 or later. Paste into Terminal:

```
curl -fsSL https://raw.githubusercontent.com/DanZhivilov/ScreenShelf/main/install.sh | bash
```

ScreenShelf installs into Applications and launches. Updates arrive automatically: the menu-bar icon shows "Update available".

## Build from source

Only Command Line Tools are needed (no full Xcode): `xcode-select --install`.

```
git clone https://github.com/DanZhivilov/ScreenShelf.git
cd ScreenShelf
bash build.sh --run
```

## Usage

| Action | What it does |
|---|---|
| ⌘⇧3 / ⌘⇧4 / ⌘⇧5 | Take a screenshot: the shelf pops up, the file is renamed |
| Click the name | Rename |
| Click the image | Select (multiple allowed) |
| Double-click | Open |
| Drag | Drag file(s) into any app |
| Right-click | Show in Finder, Pin to Top, Keep on Top, Color Picker, Hide Private Info, Copy Text, Translate Text, Open Link or QR Code, Edit, Restore Original Name |
| Buttons on hover | Edit, Copy, Move to Trash, More |
| Select shots → ⋯ button | Keep on Top or Make PDF |
| Move to Trash → Undo | Bring the screenshot back |
| Magnifier in the header | Search all history by name, app or text on the screenshot |
| Grid button / Screenshot History… in the menu | History window: all shots in a grid with search and filters |
| ⌥⇧C (turn on in Settings) | Copy the latest screenshot without opening the shelf |
| ⌥⇧S | Show / hide the shelf |
| Top-left corner | Resize the shelf |

ScreenShelf watches the folder where macOS saves screenshots. To change it: ⌘⇧5 → Options → Save to, then reopen ScreenShelf.

## How it works

Swift + SwiftUI as a Swift Package, no Xcode project. Text recognition with Vision, the shelf is an `NSPanel` with `glassEffect`. Tests: `swift test`.

The app UI is in English and Russian. On first launch it follows your system language; change it any time in Settings → General → Language. The Finder Services items always follow the macOS language.
