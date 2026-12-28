# What macOS allows

Tested on 28 Dec 2026 on the owner's MacBook Air M1, macOS 27.2.1, one display,
one Space. `scripts/probe-windows.swift` repeats the read-only checks.

## Permissions

| Permission | Needed for | When it is asked for |
| --- | --- | --- |
| Accessibility | Catching ⌘Tab, reading titles, switching to one window | First launch |
| Screen Recording | Thumbnails only | When the user turns them on |

**The name changed.** macOS 27 calls the first one "Device Control and Data Access"
in System Settings. Older versions call it "Accessibility", like the API. The app
does not name it, and opens the right page instead:
`x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`.
macOS adds the app to that list only after `AXIsProcessTrustedWithOptions` has shown
its question.

Titles come from the Accessibility API, so they do not need Screen Recording.
`CGWindowListCopyWindowInfo` returns titles only with Screen Recording: do not rely
on it for them. Chrome's title was also longer through Accessibility (125 characters
against 60), so expect a suffix to cut off.

### The permission survives updates, if signing is right

macOS remembers the permission for a *designated requirement*, taken from the
signature:

| Signed with | Requirement | Permission after a rebuild or update |
| --- | --- | --- |
| Developer ID, old or new (G2) authority | bundle id + team | Kept, also between a local build and a GitHub release |
| Apple Development | bundle id + certificate name | Kept between local builds. Asked again when moving to a release |
| Ad-hoc | hash of the code | **Lost with every build** |

Checked by verifying a locally signed file against the requirement of the
published Better Stats release. With a real permission, a rebuild with Developer ID and
the change from a local build to release 0.1.0 were tried, and it was kept.

The owner's local Developer ID certificate cannot sign after **1 February 2027**.
Local builds then fall back to Apple Development, and the permission has to be
granted once more.

## Building

Xcode 27.3 records the oldest supported macOS (15.0) as the SDK version when it
builds a Swift package. Xcode 26.6 on GitHub records the real one. macOS uses this
number to decide whether an app gets the current look, so `build.sh` sets it and
stops if it is wrong. `swift run` does not have the fix.

## Catching ⌘Tab

Active event taps (`CGEvent.tapCreate`, `.headInsertEventTap`, `.defaultTap`) get ⌘Tab
before the Dock does. `HotKey` uses two: one for modifier keys, which turns on another
one for all keys while ⌘ is held.

**Where the taps sit matters.** Out of 40 presses with Tab so soon after ⌘, this many
were caught. The rest opened the system switcher:

| Modifiers + keys | Same moment | 0.2 ms | 1 ms | 5 ms |
| --- | --- | --- | --- | --- |
| `.cgSessionEventTap` + `.cgSessionEventTap` | 1 | 29 | 36 | 38 |
| `.cghidEventTap` + `.cgSessionEventTap` (**used**) | 40 | 40 | 40 | 40 |

**The two taps can see things in the wrong order.** When ⌘ is released 0-2 ms after Tab,
the first tap can see the release before the second one sees Tab. The switcher then
stayed open, or Tab went to the system: 8 of 125 presses. So the first tap only starts the
listening, and the release counts when the second tap sees it. If it never does, the
listening ends 100 ms later. That check must be for the last release only, and must not
ask `CGEventSource.flagsState`, which can be a moment old. After that, 900 of 900 worked.

- Turning a tap off sends it `tapDisabledByUserInput`, but late: ⌘ may be down again by
  then. Do not react to it.
- `tapDisabledByTimeout` means that macOS turned the tap off for being slow. It has not
  happened in tests.
- Compared with the private `CGSSetSymbolicHotKeyEnabled`, taps are safer: when the app
  dies, they die with it. After `kill -9` the system switcher worked at once.
- With a password field in focus, ⌘Tab still worked with synthetic key presses. macOS
  treats a real keyboard more strictly there, and that was **not tried**.
- **Not tried:** removing the permission while the app runs. The app lets go of the
  keyboard as soon as macOS reports it.
- `CGEventSource.flagsState` and `keyState` follow the last event, whatever posted it. A
  mouse event without ⌘ makes a synthetic ⌘ look released, and the switcher, which
  checks this twice a second, then closes. So a test fails when someone touches the mouse.

## Finding windows

No single source is enough:

| Source | Good for | Problem |
| --- | --- | --- |
| `CGWindowListCopyWindowInfo` | Fast (5-62 ms), stacking order | Includes windows that are not really there |
| `kAXWindowsAttribute` | Real windows, titles, minimized state | 12-44 ms per app. By report, only the current Space |
| `_AXUIElementCreateWithRemoteToken` (private) | Windows on other Spaces | 20-253 ms per app for 1000 ids |

- **Ghost windows are common.** Activity Monitor, with its window closed, still
  had a 960x640 one with a title and a Space. T3 Code had a 500x500 one.
  Accessibility did not list either. So a window counts only when Accessibility
  confirms it.
- Finder's Accessibility list includes the desktop itself, with no window id and no
  subrole. Skip it.
- `_AXUIElementGetWindow` (private) gives the window id that connects the sources.
- The remote token method found the right windows of Chrome and T3 Code and no
  ghosts. Use it once per app, in the background, and only when
  `CGWindowListCopyWindowInfo` shows an unknown window on another Space
  (`CGSCopySpacesForWindows`).
- A window that is known but missing from `kAXWindowsAttribute` is explained by its
  Spaces (`CGSCopySpacesForWindows`), tried with test windows:

  | Situation | Its Accessibility element | Spaces |
  | --- | --- | --- |
  | On another Space, or full screen on one | Works | One that is not visible |
  | A hidden tab of a native tab group | Works | None |
  | Closed | Does not answer | None |

- Minimized windows are listed from every Space, but their subrole turns from
  `AXStandardWindow` into `AXDialog`.
- Palettes are `AXFloatingWindow`.

**Call `CGWindowListCopyWindowInfo` only on the main thread.** It waits for the last Core
Animation transaction of the app (`SLSConnectionSynchronizeSLSCATransaction`) and holds a
lock that the main thread needs to commit the next one. Called in the background right
after the panel closed, it stopped the main thread for 490 ms, in about 3 of 1000
switches. Seen with `sample`. `WindowServer` is the only place that calls it.

## Switching to a window

Three private functions do it, tried on macOS 27.2.1 (see `PrivateAPI.focus`):

1. `GetProcessForPID` and `_SLPSSetFrontProcessWithOptions` bring the app to the
   front with one window.
2. `SLPSPostEventRecordTo` sends that window a click far outside of it, which gives it
   the keyboard. Without it, the app keeps typing into the window it used last.
3. `kAXRaiseAction` puts the window above the app's others.

The method is known from [yabai](https://github.com/koekeishiya/yabai) (MIT). macOS
follows to other Spaces by itself.

**Mission Control stays open** when a window comes to the front, whichever way it was
brought there, and keeps the keyboard. Tried: the functions above, `AXFrontmost`,
`activate()`. While it is open, the process `WindowManager` has a window as large as the
display at layer 19, also in App Exposé. The Dock's Accessibility notifications about it
(`AXExposeShowAllWindows` and others) can be registered but never come. The private
`CoreDockSendNotification("com.apple.expose.awake")` closes it, or opens it when it is
closed, so `MissionControl` looks first. It does nothing with Stage Manager on, because
nobody has looked at the windows of `WindowManager` there.

Public `NSRunningApplication.activate()` is the fallback: it works on whole apps, and
since macOS 14 the system may ignore it when the caller is not active.

## Thumbnails

`WindowCamera` uses `SCScreenshotManager`. A picture 400 pixels wide takes about 45 ms,
listing the windows 40-80 ms, six windows together 0.3 s. The panel never waits for them.

**The filter matters.** Per picture, on macOS 27.2.1 with one display:

| Way | "Could not find display 0x0" in WindowServer | Time |
| --- | --- | --- |
| `SCContentFilter(desktopIndependentWindow:)`, any configuration | one for each picture | 80 ms |
| `SCContentFilter(display:including:)` with `sourceRect` (**used**) | none | 45-80 ms |
| `CGSHWCaptureWindowList` (private) | none | 20-50 ms |

The used one also works for windows that are covered, minimized, hidden or on another
Space. `sourceRect` counts from the corner of the display. With a second display that
was **not tried**.

`CGPreflightScreenCaptureAccess` asks another process every time and takes about 11 ms,
so the answer is remembered. AppKit loads ScreenCaptureKit into every app by itself, so
linking it costs nothing.

Others report serious problems with captures on macOS 27:

- [AltTab #6216](https://github.com/lwouis/alt-tab-macos/issues/6216): the whole
  interface lags on 27.2.1, the owner's version. The reporter had two displays.
  WindowServer logged one "Could not find display 0x0" for each capture.
- [AltTab #6232](https://github.com/lwouis/alt-tab-macos/issues/6232) and
  [#6219](https://github.com/lwouis/alt-tab-macos/issues/6219): WindowServer hangs
  and the user is logged out, on the 27.4 beta. Captures followed focus changes. The
  cause looks like a fault in macOS and is not confirmed.

The first error above is the one from #6216. Whether avoiding it also avoids the lag is
not known, so pictures are taken only while the panel is open, and one at a time.

To check:

```sh
log show --last 60m --style compact --predicate \
  'process == "WindowServer" AND eventMessage CONTAINS "Could not find display"'
```
