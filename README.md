# Simple Explorer

A file explorer for macOS that works like the one in Windows 11. Native Swift (AppKit + SwiftUI), no dependencies.

[Português](README.pt-PT.md)

![Simple Explorer window with address bar, Quick Access and file list](docs/screenshot.png)

## Features

- **Address bar** with clickable folders, subfolder menus, and a path you can edit and copy.
- **Sidebar** with pinned folders, most used folders, and drives with their free space.
- **Tabs**, details and icon views, and search by name in subfolders.
- **Cut, copy and paste** files, compatible with Finder.
- **Open with VS Code** in the app's context menu and, optionally, in Finder's.
- **Delete and replace** send items to the Trash, and ⌘Z undoes them.
- **English and European Portuguese**, following the system language.

## Install

Requires macOS 14 or later on Apple Silicon. Only tested on macOS 27.

1. Download the `.dmg` from the [latest release](https://github.com/vitorpegas95/simple-explorer/releases/latest).
2. Open it and drag **Simple Explorer** to **Applications**.
3. Open the app. macOS blocks it the first time because it is not notarized by Apple. Go to **System Settings → Privacy & Security** and click **Open Anyway**.

To add **Open with VS Code** to Finder, choose **Simple Explorer → Add “Open with VS Code” to Finder**. It then appears under **Quick Actions** when you right-click a file or folder. If it does not show up, run `killall Finder`. To remove it, delete `~/Library/Services/Open with VS Code.workflow`.

### Build from source

Requires Xcode 16 or later.

```sh
git clone https://github.com/vitorpegas95/simple-explorer.git
cd simple-explorer
./scripts/install.sh
```

## Translations

Translations are welcome, and you don't need to know Swift:

1. Copy `Resources/en.lproj` to a folder named after your language, such as `Resources/es.lproj` or `Resources/fr.lproj`.
2. In `Localizable.strings`, translate the text on the right of each `=`. Keep `%@`, `%1$@`, `%2$@` and `%ld` as they are.
3. In `Localizable.stringsdict`, translate the plural forms.
4. Open a pull request.

If you have Xcode, `swift test` checks that nothing is missing. To use the app in a language other than the system's, go to **System Settings → General → Language & Region → Applications**.

In code, wrap every visible text in `L("English text")` and add it to all languages.

## Shortcuts

| Shortcut | Action |
|---|---|
| ⌘L | Edit or copy the address |
| ⇧⌘C | Copy as path |
| Enter / F2 / ⌘⌫ | Open / rename / delete |
| ⌘X ⌘C ⌘V ⌘Z | Cut, copy, paste, undo |
| ⌥← or Backspace, ⌥→, ⌥↑ | Back, forward, up one level |
| ⌘T, ⌘W, ⌃Tab | New tab, close, next |
| ⇧⌘N | New folder |
| ⌘F, F5, Space | Search, refresh, preview |
| ⇧⌘E | Open with VS Code |
| ⇧⌘. | Show hidden items |

## Development

`swift test` runs the tests. They use temporary folders but leave a few small files in the Trash. `./scripts/make-dmg.sh` builds the release DMG.

## License

[MIT](LICENSE)
