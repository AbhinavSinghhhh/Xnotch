# XNotch

XNotch is a privacy-first macOS utility in active development. The current milestone provides a native SwiftUI app shell, a menu-bar entry point, a non-activating floating island, local file and screenshot shelves, a countdown timer, versioned theme import/export, a privacy dashboard, manually requested weather, basic system status controls, an on-device camera mirror preview, and opt-in read-only Calendar/Reminders views.

## What works today

- Menu-bar app entry with open, privacy dashboard, and quit actions.
- Overview and appearance screens with a live floating-island surface.
- App icon uses XNotch's sparkle mark, generated as a native macOS icon during packaging.
- Appearance mode, theme preset, opacity, material strength, corner radius, and reduced-motion controls applied to the app/surface.
- Versioned JSON theme import/export with schema/name validation and a 64 KiB size limit.
- Menu-bar and overview controls to show or hide a non-activating island on the main display; repositioned after display configuration changes.
- Optional hidden-until-hover mode: an invisible, narrow activation target at the top-center of the main display reveals the island with a smooth, top-anchored, Genie-inspired spring transition. After the pointer leaves, it stays open for a configurable 1–10 seconds (3 seconds by default); returning during the delay keeps it open. Turning hover reveal off returns the visible island to its compact state. The animation uses public SwiftUI/AppKit APIs and respects XNotch's Reduce animation setting. Width (240–600 pt) and height (48–160 pt) are configurable in Appearance settings; the mode is restored on launch when enabled.
- The notch opens a normal-sized, top-centered control surface with Media, Files, Clipboard, Weather, Timer, and Today sections; Media is selected by default and the brand mark stays at the left of its header.
- Media offers explicit Apple Music connection, track details and play/pause/previous/next controls; when connected, compact playback controls also appear in the closed notch. macOS may request Automation permission for Music.
- Mirror and Take Screenshot buttons sit immediately to the left of Music in the notch header; neither action is repeated in the Media tab. Volume/mute and battery remain in Media. Screenshots require Screen Recording permission on first use, save to Desktop, appear in Files, and are copied into the local Screenshots shelf.
- Clipboard history is off by default. When enabled, it saves up to 10 plain-text copies locally across launches, ignores non-text items, pauses when XNotch quits, and requires re-enabling after restart. Entries can be copied back, removed, or cleared. Approximate weather location is also opt-in, one-shot, rounded locally, and never sent until you manually refresh weather.
- Mirror opens a separate Quick Look-style preview panel without resizing the notch; closing the notch dashboard stops capture.
- Local file shelf: drop files directly onto the notch (including its hidden hover target) or use the native picker; dropped files appear in Files automatically. The shelf stores local file references, persists across launches, suppresses duplicates, and supports Finder reveal, explicit share sheet, drag-out, and remove-without-delete.
- Screenshot shelf: notch-triggered screenshots save to Desktop, appear in Files, and are copied into app-managed local storage; manually selected images are supported too. Includes duplicate detection, collision-safe names, favorites, multi-select, Quick Look, rename, Finder reveal, share, drag-out, delete, and undo. There is no Desktop watcher.
- Persistent countdown timer with presets, a custom hour/minute/second wheel up to 24 hours, expiry state, timer display in the island, and a short local alarm chime at completion.
- Opt-in Open-Meteo weather tab with current conditions, five-day high/low forecast, wind, humidity, sunrise/sunset, US AQI and PM2.5. Data is fetched only by manual refresh and cached locally for 30 minutes.
- User-triggered output volume/mute controls where the current Core Audio device supports them, plus on-demand battery/charging status.
- Mirror preview using AVFoundation; camera permission is requested only after Start Mirror, preview opens in a separate panel and stops when the notch closes, and frames are not saved.
- Calendar events for the next seven days and incomplete reminders through EventKit after separate, explicit permission actions; both are read-only in XNotch.
- Privacy dashboard reporting the actual network and permission posture of this build.
- No third-party dependencies, telemetry, analytics, or crash uploads. Weather is the only network client and runs only after explicit enablement and a manual refresh.
- Minimum deployment target: macOS 14. The package can be built with Swift 6 and Xcode 16 or newer; this workspace was checked with Swift 6.4.2 / Xcode 27.2.

The packaged app and disk image are ad-hoc signed, unsandboxed development builds and are not notarized. They do not have a Developer ID signature. The current disk image is built for the architecture of the build machine; Intel and Apple Silicon compatibility has not been verified. On first launch, macOS may require Control-click → Open. Before public distribution, sign with a Developer ID, enable hardened runtime, audit entitlements, and notarize. The surface is a single-display panel; its hover mode is positioned at the screen's top center but does not detect physical notch geometry, and it does not yet support per-display configuration or lock-screen behavior. Volume controls do not intercept hardware keys or suppress the native macOS HUD. The ordinary file shelf stores absolute paths; a future sandboxed distribution must switch to security-scoped bookmarks or app-managed copies.

## Build and test

```sh
swift test
swift build
Scripts/package-app.sh
Scripts/run-app.sh
Scripts/build-dmg.sh
```

`Scripts/build-dmg.sh` creates `dist/XNotch-2.1.0.dmg` by default. Open the image and drag `XNotch.app` to Applications. Use the packaged `.app` to exercise privacy-gated features such as Mirror and screen capture; it carries the required camera usage description and app icon. `swift run XNotch` remains available for development, but it does not supply an app-bundle privacy usage string. In Xcode, open the repository as a Swift package.

## Privacy promise

The default configuration makes no network requests and requests no macOS privacy permissions. Music automation is requested only after Connect to Music; camera access is requested only after Start Mirror; Screen Recording is requested only after Take Screenshot. Weather requires disabling local-only mode and pressing Refresh; approximate location is separately requested only if chosen. The ordinary file shelf retains only paths for files the user explicitly adds; the screenshot shelf copies only images explicitly captured or selected and keeps them under local Application Support storage. Neither shelf scans folders automatically. Clipboard history also requires explicit enablement. Sharing requires an explicit user action in the system share sheet. See [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md).

## Permissions

Music Automation, Camera, Screen Recording, Calendar, and Reminders access is requested only after the user activates the matching feature. Future integrations must be disabled until explicitly enabled, request only the permission they need at the point of use, and provide a safe fallback. See [docs/PERMISSIONS.md](docs/PERMISSIONS.md).

## Troubleshooting

- **The menu-bar item is missing:** launch XNotch from a GUI session and check the macOS menu-bar overflow area.
- **Changes do not appear on the surface:** quit and relaunch only if the app's local preferences have become inconsistent; no reset flow is implemented yet.
- **The physical notch is not covered:** hover mode uses a generic top-center panel and does not query hardware notch geometry.
- **Timer completion:** completion appears the next time the timer screen or island refreshes; no system notification is sent.
- **Weather is unavailable:** switch Local-only mode off, enable weather, enter valid latitude/longitude, then choose Refresh. The last cached result remains available offline.
- **Camera access was denied:** enable camera access for XNotch in System Settings → Privacy & Security → Camera, then return and start preview again.

## Project map

```text
Sources/XNotchApp/       SwiftUI app, AppKit panel, timer, file shelf and menu-bar UI
Sources/XNotchCore/      Validated appearance, surface geometry, timer and shelf persistence
Tests/XNotchCoreTests/   Core model tests
docs/                    Permission, architecture, compatibility, and roadmap notes
```

## Documentation

- [Privacy](PRIVACY.md)
- [Security](SECURITY.md)
- [Permissions matrix](docs/PERMISSIONS.md)
- [Architecture and module map](docs/ARCHITECTURE.md)
- [Compatibility](docs/COMPATIBILITY.md)
- [Roadmap and dependency inventory](docs/ROADMAP.md)
