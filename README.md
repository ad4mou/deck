<p align="center"><img src="design/icon.png" width="128" alt="Deck icon"></p>

# Deck

A small glass dock for macOS that shows only what you choose. Touch the bottom
edge of the screen and it's there; move away and it's gone, with no delay.

<p align="center"><img src="design/deck.png" width="720" alt="Deck with a few apps, one open app after the line, and the Trash"></p>

Deck runs next to Apple's Dock, or hides it if you ask. It has no dependencies,
never uses the network, and works without any permissions.

## Install

**[Download Deck.dmg](https://github.com/ad4mou/deck/releases/latest/download/Deck.dmg)**, open it, and drag Deck to
Applications. It's signed and notarized by Apple, and runs on Apple Silicon and Intel with macOS 15 or later.

Then open Deck and touch the bottom edge of the screen. The first time, Deck offers to hide
Apple's Dock and to start at login. Both are also in Settings → Behaviour.

**Update**: choose Quit Deck in Settings → Behaviour, then install the new download the same way. Your settings are kept.

### Build it yourself

It takes a minute or two once you have Xcode. You need macOS 15 or later and [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later (free, a large download; open it
once so it finishes setting up). Liquid Glass needs macOS 26; older versions get a blur.

Paste this into the Terminal app:

```sh
git clone https://github.com/ad4mou/deck.git && cd deck
scripts/build-app.sh install      # builds, signs and copies Deck to /Applications
open -a Deck
```

If it says something about `xcodebuild` or missing macros, run
`sudo xcode-select -s /Applications/Xcode.app` and try again.

If your account isn't an administrator, Deck goes in `~/Applications` instead.

To update, `git pull`, then run the `install` and `open` commands again.

### Uninstall

Choose Quit Deck in Settings → Behaviour first, which brings Apple's
Dock back if Deck hid it. Then delete `/Applications/Deck.app` and
`~/Library/Application Support/Deck`.

If you deleted Deck without quitting it and Apple's Dock is still missing, this
brings it back with macOS's standard settings:

```sh
defaults delete com.apple.dock autohide-delay
defaults delete com.apple.dock autohide
killall Dock
```

## Use

- **Click** an app to open it or bring it to the front.
- **Drag** to reorder. Left of the line an app always shows; right of it, only
  while it's open. Drag an icon off to remove it, or drop an app from Finder to
  add it. The Trash is always last.
- **Always show** and **Never show** are two lists you control. Apps in neither
  appear on the right while they're open.
- **Resize** by dragging a top corner.
- **Right-click** an app for its windows (◆ marks minimised ones), Show All Windows,
  Hide and Quit. Options ▸ Assign To keeps it on one desktop or all of them.
  Hold ⌥ for Hide Others and Force Quit.
- **⌘-click** shows an app in Finder, **⌥-click** hides the app you came from, and
  **⌥⌘-click** hides all the others.
- **Drop files** on an app to open them with it, or on the Trash.
- **⌃⌥D** hides Deck completely until you press it again (change it in Settings).
- **Settings**: right-click the dock, or open Deck again from Spotlight. Choose
  when the dock shows, its size, the glass and the colours.
- **Quit Deck** is at the bottom of Settings → Behaviour, or right-click either end
  of the dock.

## Hiding Apple's Dock

Off unless you turn it on, in the welcome window or Settings → Behaviour → Hide
Apple's Dock.

- Deck sets the Dock to hide itself and wait 1000 seconds before appearing
  (`autohide` and `autohide-delay` in `com.apple.dock`), then restarts it. The Dock
  keeps running, because it's also Mission Control. No other Dock setting changes.
- Your own values are saved first, in `apple-dock.plist` next to Deck's settings.
  Turning the switch off or quitting Deck puts them back exactly.
- After a crash, open Deck again: it can still put them back.
- If Deck starts at login, the Dock stays hidden through a restart.
- If you've already hidden the Dock this way yourself, Deck leaves it alone.
- Restarting the Dock reopens minimised windows, and clears unread badges until
  each app next updates its own. That's macOS, not Deck.

## Settings file

`~/Library/Application Support/Deck/settings.json`, readable JSON. Missing or
invalid fields fall back to defaults. If the file isn't valid JSON, Deck keeps a
copy as `settings.broken.json`.

Dock contents are a list of typed items:

    { "type": "app", "bundleID": "com.apple.finder" }
    { "type": "trash" }

Types this version doesn't know are kept in the file and not shown.

## Permissions

None needed. **Accessibility** is optional: it lists an app's windows, reopens
minimised ones and shows unread badges (read from Apple's Dock). Turn it on in
Settings → Behaviour. Deck uses it for nothing else.

- The edge is watched by an invisible 3-point strip, not by tracking the mouse.
- "Unless a window covers it" reads window positions, which needs no permission.
  macOS doesn't announce window moves without Accessibility access, so this mode
  checks once a second. Badges are read every few seconds while the dock is on
  screen. Hidden, the default mode has no timers.
- Assigning apps to desktops, windows on other desktops and Show All Windows use
  private macOS functions, as there are no public ones. A macOS update could
  break them. Deck keeps its assignments in its own settings.

## Development

```sh
scripts/build-app.sh debug        # "Deck Debug", with separate settings
swift test
```

The build script signs with your *Apple Development* certificate if you have one.
Without one it still works, but macOS asks for Accessibility again after each build.
To use your own bundle ID, put `BUNDLE_ID=com.yourname.deck` in
`scripts/local.env` (not in git).

| | |
|---|---|
| `Dock/DockItem.swift` | The item types |
| `Dock/DockModel.swift` | What's shown, from settings and running apps |
| `Dock/DockLayout.swift` | Positions, shared by drawing and clicks |
| `App/DockController.swift` | Windows, visibility, mouse |
| `Dock/RunningApps.swift` | App events and opening apps |
| `System/Desktops.swift` | Assigning apps to desktops |
| `System/AppleDock.swift` | Hiding Apple's Dock and putting it back |
| `System/AppWindows.swift` | Other apps' windows, and badges |
| `Debug/DebugHarness.swift` | Drives debug builds from `scripts/debug.swift` |

## License

[MIT](LICENSE)
