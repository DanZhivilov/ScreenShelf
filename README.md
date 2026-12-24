<div align="center">

<img src="ScreenShelf-icon.png" width="128" alt="ScreenShelf icon">

# ScreenShelf

### Your Mac screenshots, already named.

A menu bar app that names your screenshots, keeps them at hand and finds them by the words inside.<br>
Free and open source. Everything stays on your Mac.

[![Latest release](https://img.shields.io/github/v/release/DanZhivilov/ScreenShelf?label=release&color=f3bf4b)](https://github.com/DanZhivilov/ScreenShelf/releases/latest)
![macOS 26 or later](https://img.shields.io/badge/macOS-26%2B-1e1704?logo=apple)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-M1%20or%20later-1e1704)
[![MIT license](https://img.shields.io/badge/license-MIT-1e1704)](LICENSE)

**[Install](#install)** &nbsp;&nbsp; [How it works](#how-it-works) &nbsp;&nbsp; [Features](#features) &nbsp;&nbsp; [Privacy](#privacy-and-security) &nbsp;&nbsp; [FAQ](#faq) &nbsp;&nbsp; [Telegram](https://t.me/DanZhivilov)

<br>

<img src="docs/images/demo.gif" width="830" alt="Taking a screenshot of an error. It appears on the shelf, its date name turns into Safari checkout failed line total, and is dragged into a chat.">

</div>

<br>

You took that screenshot last week. Now you need it, and the folder is full of files called `Screenshot 2026-12-23 at 5.47.36 PM.png`.

ScreenShelf fixes that. It reads the text in every new screenshot, names the file after it and keeps the latest ones on a small shelf in the corner of your screen.

<img src="docs/images/compare.png" alt="The same six screenshots in two folders. Without ScreenShelf they are named by date and time. With ScreenShelf they have names like notes-lemon-pasta-recipe-black.">

## How it works

1. **Take a screenshot as usual.** Same shortcuts, same folder. There is nothing new to learn.
2. **It gets a name.** ScreenShelf uses the app you were in and the text in the picture, usually in under a second.
3. **Use it right away.** Drag it from the shelf into a chat, an email or a project. Need it later? Search for a word you remember from it.

Only new screenshots are renamed. The files you already have stay as they are, and you can always restore the original name.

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

<table>
<tr>
<td width="50%"><img src="docs/images/search.gif" alt="Typing the word undefined in the shelf search leaves one matching screenshot"></td>
<td width="50%"><img src="docs/images/hide.gif" alt="One click on Hide Private Info blurs a customer phone number"></td>
</tr>
<tr>
<td valign="top"><b>Search inside screenshots.</b> Find any of them by name, app or a word you remember seeing.</td>
<td valign="top"><b>Hide private info.</b> Blur phones, card numbers, emails, amounts and tokens before you share.</td>
</tr>
</table>

<table>
<tr>
<td width="33%"><img src="docs/images/drag.jpg" alt="Four images dragged from the shelf into a project"></td>
<td width="33%"><img src="docs/images/keep-on-top.jpg" alt="A cheat sheet floating above a code editor"></td>
<td width="33%"><img src="docs/images/pick-color.jpg" alt="Picking a color from a photo of a vase"></td>
</tr>
<tr>
<td valign="top"><b>Drag several at once.</b> Drop in your own images and videos too.</td>
<td valign="top"><b>Keep on top.</b> Float a screenshot above other windows while you work.</td>
<td valign="top"><b>Pick a color.</b> Click any pixel to copy its HEX.</td>
</tr>
</table>

**And also**

- **Editor.** Arrows, frames, text, crop, blur and backgrounds. Edits stay changeable and the original is kept.
- **Copy and translate text.** Get the text, links and QR codes out of a screenshot.
- **Screen recordings.** Named too, and easy to turn into a GIF.
- **Your folder.** Keep the one macOS uses, or pick another in Settings.
- **Any macOS language.** Text is read in more than 20 languages. The app is in English and Russian.
- **Light.** Reacts to file system events instead of polling, so it uses no CPU when idle.

### A closer look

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

Questions are welcome in Telegram: [@DanZhivilov](https://t.me/DanZhivilov). English or Russian, both are fine.

If ScreenShelf saves you time, a star helps other people find it.

## License

[MIT](LICENSE)
