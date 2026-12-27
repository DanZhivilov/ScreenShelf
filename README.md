<div align="center">

# ScreenShelf

**Your Mac screenshots name themselves, so you can find them again.**

<a href="https://github.com/DanZhivilov/ScreenShelf/releases/latest/download/ScreenShelf.dmg"><img src="docs/images/download.svg" width="240" alt="Download for Mac"></a>

Free and open source. For Macs with Apple silicon and macOS 26 or later.

<img src="docs/images/demo.gif" width="830" alt="Taking a screenshot of an error. It appears on the shelf, its date name turns into Checkout failed, and it is dragged into a chat.">

[Install](#install) &nbsp;&nbsp; [Features](#more-features) &nbsp;&nbsp; [Privacy](#privacy-and-security) &nbsp;&nbsp; [Tech stack](#tech-stack) &nbsp;&nbsp; [My role](#my-role) &nbsp;&nbsp; [FAQ](#faq)

</div>

## Names you can read

ScreenShelf finds what is open on every new screenshot, like a page, a chat or a file, and names it after that, usually in under a second. If it isn’t sure, it uses the app, date and time. Same shortcuts, same folder, nothing new to learn.

<img src="docs/images/compare.png" alt="The same six screenshots in two folders. Without ScreenShelf they are named by date and time. With ScreenShelf they have names like notes-Lemon-pasta-recipe.">

## Found by any word inside

Remember one word from the screenshot? Type it, and there it is.

<p align="center"><img src="docs/images/search.gif" width="720" alt="Typing the word undefined in the shelf search leaves one matching screenshot"></p>

## Private info hidden in one click

Cover phones, card numbers, emails, amounts and tokens before you share. Nothing of the text is left underneath. Detection is automatic and can miss something, so take a look before you send.

<p align="center"><img src="docs/images/hide.gif" width="720" alt="One click on Hide Private Info covers a customer phone number with a mosaic"></p>

## Install

You need a **Mac with Apple silicon (M1 or later)** and **macOS 26 or later**.

<a href="https://github.com/DanZhivilov/ScreenShelf/releases/latest/download/ScreenShelf.dmg"><img src="docs/images/download.svg" width="240" alt="Download for Mac"></a>

1. Open the downloaded **ScreenShelf.dmg** and drag ScreenShelf to **Applications**.
2. Open ScreenShelf from Applications. macOS will say it can't verify the app. Click **Done**.
3. Go to **System Settings → Privacy & Security**, scroll down, click **Open Anyway** and confirm.

<img src="docs/images/open-anyway.png" width="560" alt="Privacy & Security in System Settings with the Open Anyway button next to ScreenShelf">

You only do this once. macOS asks because ScreenShelf is signed but not notarized by Apple: that needs a paid developer account. The code is open, so you can check what it does or [build it yourself](#build-from-source).

<details>
<summary><b>Install with Terminal instead</b></summary>

Paste this line and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/DanZhivilov/ScreenShelf/main/install.sh | bash
```

The [installer](install.sh) downloads the latest release, verifies its signature, copies ScreenShelf to Applications and opens it, with no Open Anyway step. It never asks for your password.

</details>

A short welcome then helps you take the first screenshot. Only new screenshots are renamed, and you can always restore the original name.

## More features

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
- **History.** The last 1,000 screenshots. Select several to share, copy, pin or delete them together.
- **Your folder.** Keep the one macOS uses, or pick another in Settings.
- **Any macOS language.** Text is read in more than 20 languages. The app is in English and Russian.
- **Light.** Reacts to file system events instead of polling, so it uses no CPU when idle.

### A closer look

<img src="docs/images/history.png" alt="History window with a grid of twelve named screenshots, filters and search">

<p align="center"><b>History.</b> Your screenshots in one grid, with filters and search.</p>

<table>
<tr>
<td width="50%"><img src="docs/images/shelf.png" alt="The shelf in the bottom right corner of the screen with five named screenshots"></td>
<td width="50%"><img src="docs/images/settings.png" alt="Settings window with shelf color, transparency and auto-hide time"></td>
</tr>
<tr>
<td valign="top"><b>Shelf.</b> Appears in the corner after each screenshot, then hides itself.</td>
<td valign="top"><b>Settings.</b> Choose the shelf color, transparency and how long it stays.</td>
</tr>
</table>

<img src="docs/images/editor.png" alt="Editor with labeled tools and a customer phone number covered with a mosaic">

<p align="center"><b>Editor.</b> The phone number was found and covered automatically.</p>

## Shortcuts

| Action | Result |
|---|---|
| <kbd>⌘</kbd><kbd>⇧</kbd><kbd>3</kbd> / <kbd>4</kbd> / <kbd>5</kbd> | Take a screenshot or recording; the shelf appears |
| <kbd>⌥</kbd><kbd>⇧</kbd><kbd>S</kbd> | Show or hide the shelf |
| <kbd>⌥</kbd><kbd>⇧</kbd><kbd>C</kbd> | Copy the latest screenshot (turn on in Settings) |
| Click the image / the name | Select / rename |
| <kbd>⌘</kbd>-click, <kbd>⇧</kbd>-click, <kbd>⌘</kbd><kbd>A</kbd> in History | Select several |
| Double-click | Open |
| Right-click | All actions |
| Drag the top-left corner | Resize the shelf |

## Privacy and security

- **Your screenshots stay on your Mac.** Text recognition and translation run on the device with Apple frameworks.
- **No account, analytics or ads.**
- **One network request:** ScreenShelf asks GitHub for the latest version once a day. You can turn this off in Settings. Updates are downloaded from GitHub only when you choose to install them.
- **Feedback is up to you.** ScreenShelf only opens Telegram or GitHub with your text filled in, plus the app and macOS versions. You press Send yourself.
- **Private data stays out of file names.** Card numbers, phones, emails, amounts and tokens are filtered out. Detection is automatic and can miss something, so check before you share.
- **Updates are verified.** An update is installed only if it's signed with the same certificate as your current version.
- **Originals don’t outlive deleted screenshots.** The version from before edits and blur stays on your Mac so you can go back to it. Right-click the screenshot → Delete Original to erase it sooner. When you delete the screenshot, its original is erased when ScreenShelf quits or within about a day. If ScreenShelf can’t find a screenshot, Settings → Screenshots shows its original and lets you delete it.
- **No third-party code.** Only Apple frameworks.

Found a vulnerability? See [SECURITY.md](SECURITY.md).

## Tech stack

| Area | Built with |
|---|---|
| Language | Swift, Swift Package Manager |
| Interface | SwiftUI and AppKit, Liquid Glass |
| Text recognition | Vision |
| Translation | Translation, NaturalLanguage |
| Images, video and PDF | Core Image, Core Graphics, ImageIO, AVFoundation, PDFKit |
| Update signature check | Security |
| Tests | Swift Testing |

### Under the hood

<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/images/how-it-works-dark.svg">
<img src="docs/images/how-it-works-light.svg" width="640" alt="Six steps: new screenshot, folder event, read text on device, filter out private data, rename the file, shelf and History">
</picture>
</p>

- [`InboxWatcher`](Sources/ScreenShelf/Core/InboxWatcher.swift) reacts to file system events and tells macOS screenshots from other files, in any system language.
- [`OCRService`](Sources/ScreenShelf/Core/OCRService.swift) reads the text with Vision.
- [`ScreenSubject`](Sources/ScreenShelf/Core/ScreenSubject.swift) finds what is open in the main window: the chat, page, file or title.
- [`Namer`](Sources/ScreenShelf/Core/Namer.swift) builds a short file name from it, without private data.
- [`Updater`](Sources/ScreenShelf/Core/Updater.swift) checks the signature before it installs an update.

[![Latest release](https://img.shields.io/github/v/release/DanZhivilov/ScreenShelf?label=release&color=f3bf4b)](https://github.com/DanZhivilov/ScreenShelf/releases/latest)
[![MIT license](https://img.shields.io/badge/license-MIT-1e1704)](LICENSE)

## My role

I made ScreenShelf on my own: the idea, design, development and releases.

I built it with the help of Claude Code. The product decisions are mine.

## FAQ

**Why does macOS warn me on the first launch?**
The app is signed, but not notarized by Apple. Click **Open Anyway** once in System Settings → Privacy & Security. The Terminal installer checks the signature for you, so there is no warning.

**Where are my screenshots?**
In the same folder where macOS saves them. To change it, open ScreenShelf Settings → Screenshots → Choose Folder, or press <kbd>⌘</kbd><kbd>⇧</kbd><kbd>5</kbd> → Options → Save to. ScreenShelf follows the change right away.

**Can I get the original name back?**
Yes. Right-click the screenshot → Restore Original Name.

**How do I uninstall it?**
Quit it, move it to the Trash and clear its data. See [Uninstall](#uninstall) for every step.

## Uninstall

1. If you turned on **Open at login** in ScreenShelf Settings → General, turn it off.
2. Quit ScreenShelf from the menu bar and move it from Applications to the Trash.
3. Delete its data. In Finder, press <kbd>⌘</kbd><kbd>⇧</kbd><kbd>G</kbd> and paste each path:

| Path | What is there |
|---|---|
| `~/Library/Application Support/ScreenShelf` | History and originals of edited screenshots |
| `~/Library/Preferences/com.daniil.screenshelf.plist` | Settings |
| `~/Library/Caches/com.daniil.screenshelf` | Cache, including update checks |
| `~/Library/HTTPStorages/com.daniil.screenshelf` | Network data of update checks |

Or do step 3 in Terminal:

```bash
defaults delete com.daniil.screenshelf
rm -rf ~/Library/Application\ Support/ScreenShelf ~/Library/Caches/com.daniil.screenshelf ~/Library/HTTPStorages/com.daniil.screenshelf
```

Your screenshots stay where they are, with their current names. Without the originals you can’t remove blur or undo edits, so revert the screenshots you need first.

**The screenshots folder.** If you picked a folder in ScreenShelf, macOS keeps saving new screenshots there. To change it, press <kbd>⌘</kbd><kbd>⇧</kbd><kbd>5</kbd> → Options → Save to. To go back to the Desktop, paste this in Terminal:

```bash
defaults delete com.apple.screencapture location
defaults delete com.apple.screencapture location-screenshot
defaults delete com.apple.screencapture location-screenrecording
```

It’s fine if some of these lines say that the setting doesn’t exist.

## Build from source

You need the Command Line Tools (`xcode-select --install`), not the full Xcode.

```bash
git clone --depth 1 https://github.com/DanZhivilov/ScreenShelf.git
cd ScreenShelf
swift test
bash build.sh --run
```

## Feedback

Found a bug or have an idea? Open ScreenShelf **Settings → Feedback**, or [open an issue](https://github.com/DanZhivilov/ScreenShelf/issues/new/choose). Please hide anything private in screenshots you attach.

Questions are welcome in Telegram: [@DanZhivilov](https://t.me/DanZhivilov). English or Russian, both are fine.

If ScreenShelf saves you time, a star helps other people find it.

## License

[MIT](LICENSE)

---

<div align="center">

Made by **Daniil Zhivilov**

[Portfolio](https://danzhivilov.vercel.app) &nbsp;&nbsp; [GitHub](https://github.com/DanZhivilov) &nbsp;&nbsp; [Telegram](https://t.me/DanZhivilov)

</div>
