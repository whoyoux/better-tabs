# Agent notes for Better Tabs

Better Tabs is a very light macOS menu bar app that replaces the system ⌘Tab
with a Windows-style one: it lists **windows**, not apps, so two VS Code windows
are two tiles. It is free, public on GitHub, and written in native Swift with no
third-party dependencies.

**Start here:** open [docs/PLAN.md](docs/PLAN.md) and take the first unchecked
task. What macOS allows, and what was already tested, is in
[docs/MACOS-NOTES.md](docs/MACOS-NOTES.md); read it before touching windows,
shortcuts or permissions.

## Owner's decisions (28 Dec 2026)

Do not reopen these without asking the owner.

| Topic | Decision |
| --- | --- |
| Shortcut | ⌘Tab, instead of the system switcher. Quitting the app brings the system one back. |
| Layout | Large icons in a row, title under each, full title of the selected window at the bottom. |
| Thumbnails | Optional, **off by default**. Screen Recording is requested only when they are turned on. |
| Windows shown | Current desktop, minimized, other Spaces and full screen, apps hidden with ⌘H. Each can be turned off. Apps without windows are not shown. |
| While open | Shift+Tab, arrows, Escape, mouse (hover selects, click switches), W closes the window, Q quits the app. |
| Not wanted | ⌘` for one app, typing to filter, and anything else that smells of bloat. |
| Chrome | Separate windows are separate tiles. Browser tabs are not listed. |
| Menu bar | Always has an icon. |
| App icon | Two windows, graphite with an orange title bar. The owner did not like violet. |
| Launch at login | On by default, can be turned off in Settings. |
| Repository | `whoyoux/better-tabs`, public. |
| Releases | Signed with the owner's developer account, the same way as `whoyoux/better-stats`. |
| Public texts | Release notes and the README never list what was not tested. Tell the owner in the chat instead. |

Defaults chosen by the planning agent, mostly to match Better Stats. The owner
may change them: app name `Better Tabs`, executable `BetterTabs`, bundle id
`dev.whxx.bettertabs`, MIT licence, Apple Silicon only, macOS 15 or later, app in
English only, no updater, an own certificate and API key for this repo.

## Being light and fast is the main feature

The first two are checked with `scripts/measure.sh` on a release build, the other
two are printed by `scripts/test-switching.sh`. Measured after stage 3: 0.00-0.05%,
17-20 MB, usually 5-12 ms (26 ms the first time), usually 5-17 ms.

| What | Budget |
| --- | --- |
| CPU with the switcher closed, average of one core | at most 0.1% |
| Memory (`footprint`), thumbnails off, before Settings were opened | at most 25 MB |
| Panel on screen after it was asked for | at most 30 ms |
| Chosen window in front after ⌘ is released | at most 60 ms, same Space |

Rules that follow:

1. **Never look for windows when ⌘Tab is pressed.** Asking apps took 12-44 ms
   each. The list is kept up to date by notifications and is ready beforehand.
2. No polling. Nothing runs on a timer while the switcher is closed. The only
   exception is the permission window, while it is open.
3. **Listen to the keyboard only while ⌘ is held.** Normal typing never passes
   through the app. This is also a promise to users, so keep it true.
4. The keyboard callback only updates state and returns. It never calls another
   app, draws or waits. macOS turns off a slow event tap, and until then every
   key press on the Mac waits for it.
5. Every Accessibility call to another app runs off the main thread with a short
   timeout, so one frozen app cannot freeze the switcher.
6. The panel is AppKit and Core Animation, created once and reused. SwiftUI is
   only for Settings and the permission window, created on open and released on
   close.
7. With thumbnails off, nothing from ScreenCaptureKit runs.
8. No third-party dependencies, no network requests.

## Private API

Switching to one particular window, and seeing windows on other Spaces, is not
possible with public API. Every similar app uses the same few private functions.

- They live in one file, `PrivateAPI.swift`, and are looked up with `dlsym`. A
  function missing in a future macOS must turn off a feature, never stop the app
  from launching.
- Always keep a public fallback for switching.
- This rules out the Mac App Store and the App Sandbox. Notarization is fine.

**Licences:** AltTab and BetterCmdTab are GPL-3.0 and this repo is MIT. Do not
copy or translate their code. Reading their issues to learn about macOS bugs is
fine.

## Conventions

- Talk to the owner in **Polish**. Code, comments, commits and docs are in
  **English**.
- SwiftPM package plus `build.sh`, the same setup as `whoyoux/better-stats`. No
  Xcode project. Take scripts and workflows from there instead of writing new
  ones.
- `BetterTabsCore` holds the logic (order, filters, selection, layout, titles)
  and imports no UI framework. `BetterTabs` holds everything that talks to macOS.
  Tests cover `BetterTabsCore`.
- CI uses Xcode 26.6 / Swift 6.3 while the owner's Mac has Xcode 27.3. Do not use
  API that needs the macOS 27 SDK.
- Hardened runtime is on, with no entitlements.
- **Never sign a build you want to test ad-hoc.** macOS ties the Accessibility
  permission to the signature, and an ad-hoc one changes with every build.
  `build.sh` picks a local certificate by itself.

## Testing on the owner's Mac

The owner is usually working on it at the same time.

- Send test key presses and move focus only after a few seconds without keyboard
  or mouse input, and put focus back. Say so in the chat first.
- Use the windows of `scripts/test-windows.swift`, never the owner's, to test
  closing, quitting and minimizing.
- `scripts/test-switching.sh`, without arguments, with `--windows` and with `--panel`,
  tests the built app from the outside. Run all three after every change to the
  shortcut, the list, the panel or switching. One after another: they share the
  keyboard. Another agent working on the same Mac can disturb them. Do not run
  `scripts/measure.sh` meanwhile either, because it restarts the app.
- `open` does not replace a running copy with a new build. Quit it first.
- The owner uses the copy in `/Applications`. The scripts start the one in `build/` and
  bring the owner's back at the end. Do the same after your own tests, or launch at login
  cannot be turned on: macOS allows it only for installed apps.
- To see what the app sees, without titles:
  `log stream --level debug --predicate 'subsystem == "dev.whxx.bettertabs"'`.
- Look at the interface with snapshot mode instead of screenshots:
  `swift run BetterTabs -snapshot build/snapshots`. Only glass needs the real panel:
  `swift run BetterTabs -panel 7` shows it with sample tiles for 5 seconds.
- Never run `tccutil reset` for `dev.whxx.bettertabs`: the owner would have to grant
  the permission again. To test without it, use an ad-hoc signed copy with another
  bundle id and executable name.
- Do not log or commit window titles. They are private.

## How to work

1. Work on the first unchecked task in `docs/PLAN.md`. If it is marked **Owner**
   and not done, tell the owner what is needed and go on to the next task that
   does not depend on it.
2. One branch and one pull request per stage, one commit per task. A stage may
   branch from the previous one if that is not merged yet.
3. A task is done only when its "Done when" line has been checked by running it.
   Tick the box in the same commit. If something could not be verified, write
   that under the task.
4. If reality differs from the plan, fix the plan in the same commit.
5. Merge a pull request yourself when CI is green and its tasks are checked. The owner
   does not want to be asked (28 Dec 2026). Do ask before pushing a `v*` tag or
   publishing a release.

## Secrets

- Never ask for keys, certificates or passwords in chat, and never print them.
- Never commit `.p12`, `.p8`, `.cer`, `.key` or `.certSigningRequest` files.
- Signing secrets live only in the GitHub environment `release`.
