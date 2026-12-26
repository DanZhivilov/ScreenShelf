# Changelog

## 2.14.1

- Fixed: markup added in another app, like Preview, was lost after Hide Private Info or another edit in ScreenShelf. The new version of the file is now the base for your edits.
- Fixed: Quit and Install Update closed the editor without asking. Now you can save your edits, discard them or cancel.
- If a screenshot changes while its editor is open, your edits move to the new version and you can check them before saving. If they don’t fit, they are saved as a copy.
- Revert to Original asks first if the screenshot was changed in another app.

## 2.14

- New Feedback tab in Settings: write a suggestion or report a problem, then send it in Telegram or on GitHub. Also in the menu as Send Feedback.

## 2.13.1

- Names come from what is open in the main window: the chat, the page title, the file or folder. Words from the macOS menu, chat lists and the shelf no longer get into names.
- Similar screenshots of the same screen get the same name with a number.
- If it isn’t clear what is open, the name is the app, date and time.
- Names keep short words and capital letters, like Trip to Lisbon.
- History scrolls smoothly, with 50 screenshots or 1,000.
- Hide Private Info covers private data with a mosaic that is easy to see on light and dark backgrounds. Nothing of the text is left under it.
- Fixed: amounts in tenge were sometimes not hidden.

## 2.13

- New installer: open ScreenShelf.dmg and drag the app to Applications.
- New welcome in three short steps, with Open at Login, the screenshots folder and your first screenshot.
- Clearer names: the subject comes first and the app is below it. Hover to see the full file name.
- Screenshots without text show the app, date and time, so they are easy to tell apart.
- History: select several screenshots, rename, restore the original name and undo a delete, with the mouse or the keyboard.
- History keeps the last 1,000 screenshots instead of 50 and uses less memory while you scroll.
- Previews start from the top left corner, so headings are no longer cut off.
- Editor: tools have captions, and Hide Private Info is a separate button.
- Settings are divided into groups. The screenshots folder and archive have their own tab.
- The empty shelf now tells you what to do next.
- Fixed: history could be cleared when the screenshots folder was moved or access to it was lost.
- Fixed: a damaged history file is now kept as a copy instead of being overwritten.

## 2.12

- Works on a Mac in any language and with custom screenshot names.
- Reads text in every language macOS can recognize, including Chinese, Japanese, Korean and Arabic.
- Choose or create the screenshots folder in the welcome window or in Settings.
- Follows a folder change right away, no restart needed. Separate folders for screenshots and recordings work too.
- If the folder is missing or access is denied, ScreenShelf explains why and helps fix it.
- Settings and other windows always open in front of everything else.
- History is kept when the drive with your screenshots is disconnected.

## 2.11

- The very first screenshot after installation gets a proper name: text recognition is prepared during the welcome window.
- Releases use the hardened runtime and no longer contain build paths. The download is about 30% smaller.
- The installer verifies the app's signature before installing.
- Installer and instructions are in English.

## 2.10

- English interface. Switch the language in Settings → General, no restart needed.

## 2.9

- New Liquid Glass design, smoother shelf and clearer screenshot names.
- Redesigned History, Settings and editor.

## 2.8

- Keep screenshots on top of other windows, search by text, History, Hide Private Info, translation, GIFs from recordings, color picker, keyboard control and Finder Services.

Earlier versions are on the [releases page](https://github.com/DanZhivilov/ScreenShelf/releases).
