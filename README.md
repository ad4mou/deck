<p align="center"><img src="design/icon.png" width="128" alt="Deck icon"></p>

# Deck

A small glass dock for macOS that shows only what you choose. Touch the bottom
edge of the screen and it's there; move away and it's gone, with no delay.

<p align="center"><img src="design/deck.png" width="720" alt="Deck with a few apps, one open app after the line, and the Trash"></p>

Deck runs next to Apple's Dock and never changes its settings. It needs no
permissions, has no dependencies and never uses the network.

## Install

Needs macOS 15 or later, and Xcode 26 or later to build. Liquid Glass needs
macOS 26; older versions get a blur.

```sh
git clone https://github.com/ad4mou/deck.git && cd deck
scripts/build-app.sh install      # builds, signs and copies Deck to /Applications
open -a Deck
```

Then touch the bottom edge of the screen. If Apple's Dock hides itself too, both
appear there.

## Use

- **Click** an app to open it or bring it to the front.
- **Drag** to reorder. Left of the line an app always shows; right of it, only
  while it's open. Drag an icon off to remove it, or drop an app from Finder to
  add it. The Trash is always last.
- **Always show** and **Never show** are two lists you control. Apps in neither
  appear on the right while they're open.
- **Resize** by dragging a top corner.
- **Right-click** for Always Show, Never Show, Hide, Show in Finder and Quit.
- **⌃⌥D** hides Deck completely until you press it again (change it in Settings).
- **Settings**: right-click the dock, or open Deck again from Spotlight. Choose
  when the dock shows, its size, the glass and the colours.

## Settings file

`~/Library/Application Support/Deck/settings.json`, readable JSON. Missing or
invalid fields fall back to defaults. If the file isn't valid JSON, Deck keeps a
copy as `settings.broken.json`.

Dock contents are a list of typed items:

    { "type": "app", "bundleID": "com.apple.finder" }
    { "type": "trash" }

Types this version doesn't know are kept in the file and not shown.

## Permissions

None.

- The edge is watched by an invisible 3-point strip, not by tracking the mouse.
- "Unless a window covers it" reads window positions, which needs no permission.
  macOS doesn't announce window moves without Accessibility access, so this mode
  checks once a second. The other modes have no timers.

## Development

```sh
scripts/build-app.sh debug        # "Deck Debug", with separate settings
swift test
```

The build script signs with your *Apple Development* certificate if you have one.
To use your own bundle ID, put `BUNDLE_ID=com.yourname.deck` in
`scripts/local.env` (not in git).

| | |
|---|---|
| `Dock/DockItem.swift` | The item types |
| `Dock/DockModel.swift` | What's shown, from settings and running apps |
| `Dock/DockLayout.swift` | Positions, shared by drawing and clicks |
| `App/DockController.swift` | Windows, visibility, mouse |
| `Dock/RunningApps.swift` | App events and opening apps |
| `Debug/DebugHarness.swift` | Drives debug builds from `scripts/debug.swift` |

## License

[MIT](LICENSE)
