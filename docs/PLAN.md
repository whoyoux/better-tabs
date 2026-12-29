# Better Tabs: plan

Tasks are in order. Take the first unchecked one. Decisions, budgets and working
rules are in [AGENTS.md](../AGENTS.md); what macOS allows is in
[MACOS-NOTES.md](MACOS-NOTES.md).

| Stage | Result |
| --- | --- |
| 1. Skeleton | A signed app sits in the menu bar and has its one permission |
| 2. Switching | A quick ⌘Tab jumps to the previous window |
| 3. The panel | Holding ⌘ shows the tiles. **Usable every day from here** |
| 4. Settings | A few options, and the app starts with the Mac |
| 5. Signed release | A tag produces a notarized DMG on GitHub |
| 6. Thumbnails | An optional preview of each window |
| 7. Version 1.0 | Icon, edge cases, README, release |

Stage 5 needs the owner once (task 5.2). Stage 6 does not depend on it, so carry
on if that task is waiting.

## How it works for the user

```
┌──────────────────────────────────────────────────────┐
│            ▓▓▓▓▓▓▓▓▓▓                                │
│   ┌────┐   ▓ ┌────┐ ▓   ┌────┐    ┌────┐    ┌────┐   │
│   │ VS │   ▓ │ VS │ ▓   │ T3 │    │ Ch │    │ Ch │   │
│   └────┘   ▓ └────┘ ▓   └────┘    └────┘    └─▁──┘   │  ▁ = minimized
│  AppDele…  ▓README.m▓   Natywny   GitHub:   YouTube  │
│  better-s… ▓better-t▓   przełąc…  whoyoux…           │
│            ▓▓▓▓▓▓▓▓▓▓                                │
│                                                      │
│               README.md — better-tabs                │
└──────────────────────────────────────────────────────┘
```

- **Tap ⌘Tab:** goes straight to the previous window. No panel flashes.
- **Hold ⌘:** the panel appears after about 120 ms. Tab goes on, Shift+Tab goes
  back, arrows move, and both ends wrap around, except while a key is held down.
  Releasing ⌘ switches. Escape cancels.
- **Order:** most recently used window first, like Windows. The second tile is
  selected at the start.
- **Mouse:** hovering selects and a click switches. The pointer counts only after
  it has moved, so a panel that opens under it changes nothing.
- **W** closes the selected window, **Q** quits its app. Both ask politely, so an
  app can still show "Save changes?". A tile goes away only when its window does.
- **Titles** take two lines. The app's name at the end is cut off, since the icon
  already says it: "GitHub - Google Chrome" becomes "GitHub".
- Tiles wrap into more rows, then get smaller. There is no scrolling.
- The panel opens on the display with the active window.

---

## Stage 1: Skeleton

- [x] **1.1 Repository.** After the owner accepts this plan: commit it, create the
  public GitHub repo `whoyoux/better-tabs` with a short description, and push.
  *Done when* the plan is visible on GitHub.
- [x] **1.2 Package.** `Package.swift` as in Better Stats, with targets
  `BetterTabs`, `BetterTabsCore` and `BetterTabsCoreTests`. MIT `LICENSE`,
  `.gitignore`.
  *Done when* `swift build` and `swift test` pass.
- [x] **1.3 App bundle.** `build.sh` from Better Stats with new names. When
  `SIGN_IDENTITY` is not set, use a local Developer ID certificate, then an Apple
  Development one, and only then ad-hoc, with a warning that macOS will forget the
  permission.
  *Done when* the app has no Dock icon and
  `codesign --verify --strict` passes.
- [x] **1.4 CI.** `.github/workflows/build.yml` from Better Stats: tests and an
  ad-hoc build, no secrets, actions pinned to commit SHAs.
  *Done when* the run is green on GitHub.
- [x] **1.5 Menu bar item and permission.** An icon with a menu: Settings (from
  stage 4) and Quit. Without the Accessibility permission, show a small window
  that says why it is needed, with one button that opens the right page of System
  Settings. The app starts working as soon as it is granted, without a restart.
  While it is missing, the menu says so.
  *Done when* granting works from a clean state, and a rebuilt app keeps the
  permission.

  *Checked* on macOS 27.2.1: the owner granted it from a clean state, the window
  closed by itself without a restart, and the rebuilt app still had it. The menu,
  the warning icon and quitting were tried on a copy without the permission. The
  app uses 11 MB. Taking the permission away while the app runs was not tried:
  task 2.5 does that.

## Stage 2: Switching

- [x] **2.1 Test windows.** `scripts/test-windows.swift`: a tiny app that opens
  labelled windows on request (normal, minimized, dialog, one that asks before
  closing, one that stops responding for 10 s) so that nothing is tested on the
  owner's windows.
  *Done when* two copies can run at once with several windows each.
- [x] **2.2 Switch to one window.** `WindowActivator`: brings exactly one window
  to the front and gives it the keyboard, without pulling the app's other windows
  along. Restores minimized windows and hidden apps, and follows windows to other
  Spaces. Private call first, public fallback second.
  *Done when* it works from the background on test windows in each of those
  states, and keys typed right after land in the right window.

  *Checked* with two test apps: the window had the keyboard 2-33 ms after the call,
  61 ms when leaving full screen, and typed keys landed in it. That covers windows
  of the same app, minimized windows, hidden apps, and full screen in both
  directions. Other windows of the app stayed where they were. An app that does
  not respond comes to the front once it responds again.
- [x] **2.3 Window list.** `WindowTracker` keeps the list from notifications:
  apps starting, quitting, hiding and activating (`NSWorkspace`), and windows
  opening, closing, getting focus, minimizing and changing title (`AXObserver`).
  Finds windows on other Spaces at launch. Leaves out closed "ghost" windows,
  tooltips, palettes and hidden tabs of native tab groups.
  *Done when* the list matches what is really open for Chrome, VS Code, T3 Code,
  Finder with tabs, Terminal with tabs, a full-screen window and a second Space,
  and a frozen app delays nothing else.

  *Checked* with `scripts/test-switching.sh --windows` and by restarting the app while
  a test window was in full screen and another one minimized: both were found. The
  owner's Chrome, T3 Code and System Settings were listed correctly. Native tabs were
  tried with a test app, not with Finder or Terminal, and VS Code was not running.
- [x] **2.4 Recent order.** In `BetterTabsCore`: the order in which windows had
  focus, however the user got there (⌘Tab, click, Dock, Mission Control). At launch
  it starts from the stacking order on screen.
  *Done when* unit tests cover it. A window that closes while selected belongs to 3.3.
- [x] **2.5 The shortcut.** `HotKey`: an event tap for modifier keys only, and a
  second one for other keys that is on only while ⌘ is held. Both on their own
  thread. Comes back after macOS turns a tap off, and **removes both taps at once
  when the permission is taken away**, because a leftover tap can block the
  keyboard. Quitting or crashing returns the system switcher by itself.
  *Done when* ⌘Tab 1 ms after ⌘ is caught 100 times out of 100, other ⌘ shortcuts
  still work, revoking the permission leaves the keyboard working, and the
  behaviour in a password field is written down.

  *Checked:* 100 of 100, and all 160 in a separate test with even shorter gaps. Later
  a very quick *release* turned out to fail in 8 of 125 presses. Since stage 4 it is 900
  of 900, and the test script covers it.
  Other shortcuts reach the app. Two things need the owner: taking the permission
  away while the app runs, and a password field with the real keyboard.
- [x] **2.6 Quick switch.** Join the pieces: tapping ⌘Tab goes to the previous
  window, tapping it again returns.
  *Done when* it works between two windows of one app and between two apps, and
  the time from releasing ⌘ is measured.

  *Result* (28 Dec 2026, MacBook Air M1): the new window has the keyboard 10 ms after
  ⌘ is released (median), 24 ms at worst, also to and from full screen. With no window
  activity the app uses 0.05% of a core and 12 MB.

## Stage 3: The panel

- [x] **3.1 Layout and snapshot mode.** Tile sizes, rows and shrinking as pure
  functions in `BetterTabsCore`. Extend the debug-only `-snapshot <folder>` argument,
  which already draws the permission window: render the panel to PNG with sample
  windows, in light and dark, with 1, 2, 7, 15 and 40 windows.
  *Done when* the PNG files look right. Look at them after every task below.
  Checked: rows are balanced, and icons (72 pt) get smaller only when the rows do
  not fit, which takes more than 40 windows on a 1680x1050 display.
- [x] **3.2 The panel.** A non-activating `NSPanel` above everything, also over
  full-screen apps. Liquid Glass on macOS 26 and later, `NSVisualEffectView`
  before. Icons are cached. Small marks for minimized windows and hidden apps.
  Respects Reduce Transparency, Increase Contrast and Reduce Motion.
  *Done when* it opens within the budget and never takes focus from the active
  app.
  Checked: 2 ms (30 ms the first time, so that happens unseen at the start). There
  are no animations, so Reduce Motion changes nothing. The look before macOS 26 and
  with Reduce Transparency was not seen.
- [x] **3.3 Keyboard.** Tab, Shift+Tab, arrows, Escape, releasing ⌘, holding Tab to
  repeat, and the 120 ms delay. The state machine is in `BetterTabsCore`.
  *Done when* unit tests cover every path, including ⌘ released before the panel
  is drawn and the selected window closing by itself.
  Checked, also from the outside with `scripts/test-switching.sh --panel`. While a
  key is held down the selection stops at the end instead of going around. In case
  macOS does not report that ⌘ was released, an open switcher looks twice a second.
- [x] **3.4 Mouse.** Hover and click as described above, and a click outside
  cancels.
  *Done when* it works by hand and an unmoved pointer changes nothing.
  Checked with synthetic mouse events. The pointer has to move more than 3 points,
  so a shaken desk selects nothing.
- [x] **3.5 W and Q.** Close through the window's own close button, quit with
  `terminate()`, never by force. Better Tabs keeps the panel open and moves the
  selection to the next tile.
  *Done when* both work on test windows, and a window that asks "Save changes?"
  keeps its tile.
  Checked with `scripts/test-switching.sh --panel`. Closing also works on minimized
  windows and in hidden apps. Finder is never quit, because the desktop would go
  with it.
  Three of about ten test runs had one failure each. One was a real mistake: a very
  quick ⌘Tab could get lost (fixed in stage 4, see [MACOS-NOTES.md](MACOS-NOTES.md)).
  The other two, a panel that closed and a window that lost the keyboard, did not come
  back in later runs and are not explained. The script now prints what happened.
- [ ] **3.6 Cost check.** `scripts/measure.sh` from Better Stats, plus times for
  opening the panel and switching.
  *Done when* the results are written below, the budgets in AGENTS.md are updated,
  and **the owner has used it for a day** and said what feels wrong.
  Measured on a MacBook Air M1 with 6 windows open: 0.00% CPU and 17 MB with the
  switcher closed, 19 MB after opening it 21 times. Drawing the panel usually takes
  5-12 ms, 26 ms the first time. The chosen window has the keyboard after 16 ms, 31 ms
  at most. *Still open:* the owner's day of use.

## Stage 4: Settings

- [x] **4.1 Preferences.** Typed wrapper over `UserDefaults` with defaults in one
  place. Changes apply at once.
- [x] **4.2 Settings window**, one page:
  - Launch at login
  - Shortcut: ⌘Tab or ⌥Tab
  - Tile size: small, medium, large
  - Show: minimized windows, other Spaces and full screen, hidden apps
  - Version, a link to GitHub, and the state of the permission

  *Done when* it opens in front although the app has no Dock icon, and every
  option takes effect without a restart.
  Checked by clicking through the running app with Accessibility, except the switch for
  other Spaces: unit tests cover it. Opening the app again also shows Settings, for a
  menu bar without room for the icon. SwiftUI adds about 17 MB when Settings open for
  the first time. Opening them again adds nothing, but macOS keeps it until the app
  quits.
- [ ] **4.3 Launch at login** with `SMAppService.mainApp`. Turned on once at the
  first launch from `/Applications`, never for development builds. The switch
  shows the real system state.
  *Done when* the app starts by itself after logging out and in. Ask the owner to
  confirm this one.
  The code and its tests come from Better Stats. *Still open:* trying it with a copy in
  `/Applications`, now that 0.1.0 is out.

## Stage 5: Signed release from GitHub

Everything here already works in `whoyoux/better-stats`. Copy it and change the
names.

- [x] **5.1 Scripts and workflow.** `setup-signing.sh` with its test, `release.sh`,
  `release.yml` and `RELEASING.md`.
  *Done when* the test passes and `release.sh --skip-notarization` makes a DMG that
  opens and runs.
  Checked: the test passes, the signature in the DMG is valid, the app started from it
  and still had its permission. The DMG has 272 KB.
- [x] **5.2 Owner: create the certificate and the API key.** The same steps as for
  Better Stats. Its private key was deleted from the Mac on purpose and GitHub never
  shows secrets, so it cannot be reused. The API key can be, if the owner kept the
  `.p8` file.
  *Done when* `gh secret list --env release` shows the five names.
- [x] **5.3 First signed build.** After the owner agrees, tag `v0.1.0`.
  *Done when* the DMG downloaded from GitHub passes `spctl` and
  `stapler validate`, and replacing the local build with it does **not** ask for
  the Accessibility permission again.
  Checked: all of it, with the files from GitHub. The copy was started from a temporary
  folder.

## Stage 6: Thumbnails

- [ ] **6.1 Switch in Settings**, off by default, with one sentence about what it
  needs. Turning it on requests Screen Recording. macOS does not tell when the user
  refuses, so the switch stays on, Settings say what is missing, and tiles show icons.
  *Done when* the app with thumbnails off never asks and never uses
  ScreenCaptureKit.
  *Still open:* turning it on in the real app and allowing it, which needs the owner.
  Everything else was tried with the permission of the terminal.
- [x] **6.2 Capture.** Only while the panel is open, one window at a time, small
  images, starting with the selected window. Never in the background and never on
  a focus change: that is where others see macOS 27 hang (see
  [MACOS-NOTES.md](MACOS-NOTES.md#thumbnails)). The panel opens at once with icons
  and images fade in. A new picture is never requested before the last one has come
  back. The last image of each window is kept while the app runs, within 16 MB.
  *Done when* opening the panel is as fast as with thumbnails off, and WindowServer
  logs no display errors during a day of use.
  Checked: the panel opens in 2-11 ms, six pictures are there after 0.3 s, and
  WindowServer logged nothing. A day of use comes with 7.3.
- [x] **6.3 Tiles with images.** Larger tiles, the app icon in the corner, and an
  icon alone when there is no image.
  *Done when* the snapshots look right and memory is measured and written below.
  Checked: 21 MB with six windows after opening the panel six times, 3 MB more than
  with icons.

## Stage 7: Version 1.0

- [x] **7.1 App icon.** Show the owner two or three options first.
  The owner chose two windows, in graphite with an orange title bar. Both files in
  `assets` come from [Better IconKit](https://github.com/whoyoux/better-iconkit): in that
  repository run `better-iconkit export examples/graphite/icons/better-tabs.svg --out out --for mac`.
- [ ] **7.2 Edge cases.** Two displays, one with its own Spaces, Stage Manager,
  Mission Control open, a notched display if available, screen sharing, fast user
  switching, waking from sleep, VoiceOver labels on tiles.
  Done and tested by `scripts/test-switching.sh`: Mission Control closes after a choice,
  and accessibility tools can find, read and press the tiles.
  *Still open*, because each needs the owner or other hardware: a second display, Stage
  Manager (it changes the desktop of whoever works on this Mac), a notch, screen
  sharing, another user account, sleep (comes with 7.3), and listening to what VoiceOver
  says while Tab is pressed.
- [ ] **7.3 Long run.** Leave the release build running for a day of normal work.
  *Done when* CPU and memory are in budget, memory has not grown, and the shortcut
  never stopped working.
- [x] **7.4 README.** Screenshots, install steps, why the permission is needed, and
  a privacy note: no network requests, and keys are seen only while ⌘ is held.
  `scripts/make-screenshots.sh` repeats the pictures.
- [x] **7.5 Release 1.0.0** after the owner tries the build and agrees.
  The owner asked for it on 28 Dec 2026, before the open tasks above. They stay open.
  Checked: the files from GitHub pass `spctl` and `stapler validate`, and the copy in
  `/Applications` kept its settings, permissions and launch at login.

## Not in 1.0

Browser tabs as tiles, searching, ⌘` for one app, window tiling, a list of
excluded apps, themes, trackpad gestures, automatic updates, Intel Macs,
translations.
