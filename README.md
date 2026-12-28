<img src="assets/icon.svg" width="96" height="96" alt="">

# Better Tabs

⌘Tab for macOS that works like Alt+Tab on Windows: it shows every **window**, not
just every app. Two editor windows are two tiles, and you go straight to the one you
want.

Free, open source, native Swift, no dependencies.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshot-dark.png">
  <img src="assets/screenshot-light.png" width="860" alt="The switcher: seven windows as large icons with titles in a row, the second one is selected and its full title is at the bottom">
</picture>

## Install

1. Download the `.dmg` from the
   [latest release](https://github.com/whoyoux/better-tabs/releases).
2. Open it and drag Better Tabs to Applications.
3. Open Better Tabs and allow it to switch windows. The app shows the way.
4. Press ⌘Tab.

You need a Mac with Apple Silicon and macOS 15 or later. Releases are signed and
notarized by Apple.

Quit Better Tabs from the menu bar, and the switcher of macOS is back. There is no
automatic update. Settings have a link to new versions.

## What it does

| While you hold ⌘ | |
| --- | --- |
| Tab, Shift+Tab | Next and previous window |
| Arrows | Move in any direction |
| Mouse | Point to select, click to switch |
| W | Close the selected window |
| Q | Quit its app |
| Escape | Close the switcher and stay where you are |

- **The last used window comes first**, so a quick ⌘Tab goes back and forth between
  two windows, also of the same app.
- **All your windows**: minimized, on other Spaces, in full screen and of hidden apps.
  You can turn each of these off.
- **Window contents** instead of icons, if you want them. Off by default.
- **⌥Tab instead**, if you want to keep the ⌘Tab of macOS.
- **Launch at login**, which you can turn off.

Browser tabs are not listed, only browser windows.

## How light it is

Measured on a MacBook Air M1 with macOS 27:

| | |
| --- | --- |
| CPU with the switcher closed | 0.00-0.05% of one core |
| Memory | 17-20 MB, about 35 MB after you open Settings |
| From releasing ⌘ to typing in the other window | usually 5-17 ms |

Better Tabs learns about windows when they open, close or change, so nothing runs on a
timer and there is nothing to look up when you press ⌘Tab. `scripts/measure.sh` and
`scripts/test-switching.sh` repeat the measurements on your Mac.

## Permissions and privacy

**One permission is needed.** System Settings calls it Accessibility, or Device
Control and Data Access since macOS 27. Without it, no app can catch ⌘Tab, read the
titles of windows or bring one to the front.

macOS describes it broadly, so this is what Better Tabs does with it:

- It sees the keys you press **only while you hold ⌘** (or ⌥, if you chose that). Normal
  typing never passes through it.
- It keeps the titles of open windows in memory, to show them. It does not save them.
- It makes no network requests at all. No analytics, no accounts, no update check.

**Screen Recording is optional.** macOS asks for it only when you turn on window
contents. The pictures are taken when the switcher opens and stay in memory.

macOS has no public way to bring one particular window to the front, so like other
window switchers, Better Tabs uses a few private functions of macOS. They are all in
[one file](Sources/BetterTabs/PrivateAPI.swift).

## Build it yourself

You need Xcode 26.6 or later.

```sh
./build.sh            # builds "build/Better Tabs.app"
./build.sh --install  # also copies it to Applications and opens it
swift test
```

Without a certificate from Apple, macOS forgets the permission after every build.

- [Plan](docs/PLAN.md)
- [What macOS allows](docs/MACOS-NOTES.md)
- [How to release](docs/RELEASING.md)

## License

[MIT](LICENSE)
