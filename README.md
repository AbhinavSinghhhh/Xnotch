# XNotch

XNotch is a privacy-first macOS utility for turning the notch into a genuinely useful control surface. Version 3.0 builds on the 2.1 milestone with hardware notch-aware geometry, a more reliable hover engine, multi-display selection, responsive notch chrome, auto-checking opt-in Apple Music and Spotify controls, and automatic 20-minute weather updates.

For app download this dist/XNotch-3.0.0.dmg

## Screenshots

<p align="center">
  <img src="docs/screenshots/compact-island.png" width="720" alt="XNotch compact island wrapped around the notch with brand and window controls in the wings">
</p>

| Media · auto-detect + Connect fallback | Weather · updates every 20 minutes |
| --- | --- |
| <img src="docs/screenshots/media.png" width="420" alt="XNotch Media tab with Music and Spotify picker, playback status, and Connect button"> | <img src="docs/screenshots/weather.png" width="420" alt="XNotch Weather tab with current conditions, automatic update toggle, Refresh button, and forecast metrics"> |
| **Timer · aligned hour, minute, second wheels** | **Timer · stacked cleanly at narrow widths** |
| <img src="docs/screenshots/timer.png" width="420" alt="XNotch Timer tab with aligned hr, min, and sec wheels next to the Start button"> | <img src="docs/screenshots/timer-narrow.png" width="420" alt="XNotch Timer tab with wheels and Start button stacked at a narrow island width"> |

> Screenshots are rendered from the app's SwiftUI surface on a notched Mac; weather values are sample data.

## What's new in 3.0.0

- **Hardware notch-aware geometry:** The island attaches flush to the top edge on notched Macs, reserves the physical camera housing, and places the XNotch brand and window controls in the menu-bar wings when they fit. Geometry comes from public `NSScreen.safeAreaInsets` and auxiliary menu-bar areas, with a responsive header fallback when the wings are narrow and a floating below-menu-bar layout on non-notched displays.
- **New hover engine:** A collapsed/compact/dashboard state machine uses pointer-location polling at 30 Hz with no Input Monitoring or Accessibility permission. The trigger is confined to the notch band (or a small top-center strip), the dashboard dismissal delay is configurable from 1–10 seconds, and collapse pauses during text editing, held mouse buttons, modal panels, pickers, mirror preview, screenshots, location lookup, and media connections. Explicitly opened panels are left alone until the pointer visits them.
- **Display selection and responsive layouts:** Automatic mode prefers the built-in notched display, while a persisted per-display picker lets you choose another display. Changes are re-resolved when displays connect or disconnect. Media, Weather, and Timer pages adapt to narrow widths, wing controls no longer clip, and the Timer wheel labels and columns stay aligned instead of wrapping beside the Start button.
- **Auto-detecting Music and Spotify controls:** XNotch checks installed and running players locally, prefers the active player, and offers a player picker when both are installed. A single **Connect** grants macOS Automation and opens the selected player if needed. Playback state, track details, progress, and transport controls then auto-check every 5 seconds without repeated refreshes, and also appear in the notch header. If playback is not detected, the player stops, or access fails, **Connect** returns with the status or error.
- **Automatic weather every 20 minutes:** Opt-in weather now refreshes automatically every 20 minutes while XNotch is open, weather is enabled, Local-only mode is off, and coordinates are set. The automatic toggle is on by default and can be turned off for manual-only use; **Refresh** always works immediately. Current conditions, five-day forecast, metrics, AQI, and a 30-minute local cache remain local until a request is allowed. Location Services stays opt-in and one-shot.
- **Notes scratchpad and refreshed privacy view:** A local-only Notes tab stores up to 20,000 characters in app preferences with copy and clear actions. The Privacy dashboard reports the real network, media automation, and permission posture, and no telemetry, analytics, or third-party packages were added.
- **More test coverage:** The suite now covers notch geometry, display-coordinate layout, wing thresholds, and weather auto-refresh policy alongside existing core model, timer, shelf, screenshot, and weather-client tests.

## What works today

- Menu-bar app entry with open, privacy dashboard, island, and quit actions.
- Overview and appearance screens with a live floating-island preview.
- App icon uses XNotch's sparkle mark, generated as a native macOS icon during packaging.
- Appearance mode, theme preset, opacity, material strength, corner radius, and reduced-motion controls applied to the app/surface.
- Versioned JSON theme import/export with schema/name validation and a 64 KiB size limit.
- **Hardware notch-aware island:** on a notched Mac the surface attaches flush to the top edge, wraps the physical camera housing, and places its brand mark and window controls in the menu-bar wings on either side of the notch. Geometry is derived from public `NSScreen` safe-area and auxiliary menu-bar APIs. When the wings are too narrow for controls they move into the header below the housing, and the media card and timer layout adapt to narrow widths. On displays without a notch the island floats just below the menu bar with rounded corners on all sides.
- **Display choice:** automatic selection prefers the built-in notched display, with a manual per-display picker in Appearance settings. The choice is persisted and re-resolved after display configuration changes.
- **Reliable hover reveal:** an invisible trigger confined to the notch band (or a small top-center strip on non-notched displays) reveals the dashboard when the pointer enters. After the pointer leaves, the island stays open for a configurable 1–10 seconds (3 seconds by default); returning during the delay keeps it open. Hover mode uses pointer-location polling that requires no Input Monitoring or Accessibility permission, suspends while text is being edited, a mouse button is held, a modal picker or mirror preview is active, or a Connect/location prompt is in flight, and leaves an explicitly opened panel alone until the pointer has visited it. Turning hover reveal off returns the island to its compact state. Width (240–600 pt) and height (48–160 pt) are configurable in Appearance settings.
- The notch opens a normal-sized, top-centered control surface with Media, Files, Clipboard, Weather, Timer, Today, and Notes sections; Media is selected by default.
- **Media:** auto-detecting Apple Music and Spotify controls. XNotch detects installed players, prefers the player that is already running, and shows a player picker when multiple are available. Press Connect once to grant macOS Automation for the selected player; if it is not running, Connect opens it. After connection, track details, elapsed/total time, and previous/play-pause/next controls update automatically every few seconds without repeated refreshes. Controls also appear in the notch header while connected. Whenever playback cannot be read automatically, the Connect option returns with the player's status and any error. macOS may request Automation permission separately for each player.
- Mirror and Take Screenshot buttons sit in the notch header; neither action is repeated in the Media tab. Volume/mute and battery remain in Media. Screenshots require Screen Recording permission on first use, save to Desktop, appear in Files, and are copied into the local Screenshots shelf.
- **Notes scratchpad:** a local-only text pad in the notch with a 20,000-character limit, copy, and clear actions. Text is stored in local app preferences and is never sent anywhere.
- Clipboard history is off by default. When enabled, it saves up to 10 plain-text copies locally across launches, ignores non-text items, pauses when XNotch quits, and requires re-enabling after restart. Entries can be copied back, removed, or cleared. Approximate weather location is also opt-in, one-shot, rounded locally, and never requested automatically; it is sent to Open-Meteo only after weather is enabled and automatic or manual updates are allowed.
- Mirror opens a separate Quick Look-style preview panel without resizing the notch; closing the notch dashboard stops capture.
- Local file shelf: drop files directly onto the notch (including its hidden hover trigger) or use the native picker; dropped files appear in Files automatically. The shelf stores local file references, persists across launches, suppresses duplicates, and supports Finder reveal, explicit share sheet, drag-out, and remove-without-delete.
- Screenshot shelf: notch-triggered screenshots save to Desktop, appear in Files, and are copied into app-managed local storage; manually selected images are supported too. Includes duplicate detection, collision-safe names, favorites, multi-select, Quick Look, rename, Finder reveal, share, drag-out, delete, and undo. There is no Desktop watcher.
- Persistent countdown timer with presets, a custom hour/minute/second wheel up to 24 hours, expiry state, timer display in the island, and a short local alarm chime at completion.
- Opt-in Open-Meteo weather tab with current conditions, five-day high/low forecast, wind, humidity, sunrise/sunset, US AQI and PM2.5. While weather is enabled, Local-only mode is off, and coordinates are set, automatic updates run every 20 minutes and remain available as a toggle (on by default). Manual Refresh with its own on-demand request stays available, and results are cached locally for 30 minutes.
- User-triggered output volume/mute controls where the current Core Audio device supports them, plus on-demand battery/charging status.
- Mirror preview using AVFoundation; camera permission is requested only after Start Mirror, preview opens in a separate panel and stops when the notch closes, and frames are not saved.
- Calendar events for the next seven days and incomplete reminders through EventKit after separate, explicit permission actions; both are read-only in XNotch.
- Privacy dashboard reporting the actual network and permission posture of this build.
- No third-party dependencies, telemetry, analytics, or crash uploads. Weather is the only network client; it stays off until explicitly enabled with Local-only mode off, then refreshes automatically every 20 minutes unless that toggle is turned off, with manual Refresh always available.
- Minimum deployment target: macOS 14. The package can be built with Swift 6 and Xcode 16 or newer; this workspace was checked with Swift 6.4.4 / Xcode 27.3.

The packaged app and disk image are ad-hoc signed, unsandboxed development builds and are not notarized. They do not have a Developer ID signature. The current disk image is built for the architecture of the build machine; Intel and Apple Silicon compatibility has not been verified. On first launch, macOS may require Control-click → Open. Before public distribution, sign with a Developer ID, enable hardened runtime, audit entitlements, and notarize. The island shows on one chosen display at a time; it does not yet support independent surfaces on several displays at once or lock-screen behavior. Volume controls do not intercept hardware keys or suppress the native macOS HUD. The ordinary file shelf stores absolute paths; a future sandboxed distribution must switch to security-scoped bookmarks or app-managed copies.

## Build and test

```sh
swift test
swift build
Scripts/package-app.sh
Scripts/run-app.sh
Scripts/build-dmg.sh
```

`Scripts/build-dmg.sh` creates `dist/XNotch-3.0.0.dmg` by default. Open the image and drag `XNotch.app` to Applications. Use the packaged `.app` to exercise privacy-gated features such as Mirror and screen capture; it carries the required camera usage description and app icon. `swift run XNotch` remains available for development, but it does not supply an app-bundle privacy usage string. In Xcode, open the repository as a Swift package.

## Privacy promise

The default configuration makes no network requests and requests no macOS privacy permissions. Media automation is requested only after Connect to a chosen player (Music or Spotify); after that one-time connection XNotch checks playback automatically while running, and Connect returns whenever playback cannot be read. Camera access is requested only after Start Mirror; Screen Recording is requested only after Take Screenshot. Weather stays off until Local-only mode is disabled and weather is enabled; automatic updates then run every 20 minutes while XNotch is open (toggle them off for manual Refresh only), and approximate location is separately requested only if chosen. The ordinary file shelf retains only paths for files the user explicitly adds; the screenshot shelf copies only images explicitly captured or selected and keeps them under local Application Support storage. Neither shelf scans folders automatically. Clipboard history and the Notes scratchpad are local-only; clipboard history requires explicit enablement. Sharing requires an explicit user action in the system share sheet. See [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md).

## Permissions

Music or Spotify Automation, Camera, Screen Recording, Calendar, and Reminders access is requested only after the user activates the matching feature. Playback checks run automatically only after a successful Connect grant; weather requests run only after explicit weather enablement with Local-only mode off. Future integrations must be disabled until explicitly enabled, request only the permission they need at the point of use, and provide a safe fallback. See [docs/PERMISSIONS.md](docs/PERMISSIONS.md).

## Troubleshooting

- **The menu-bar item is missing:** launch XNotch from a GUI session and check the macOS menu-bar overflow area.
- **Changes do not appear on the surface:** quit and relaunch only if the app's local preferences have become inconsistent; no reset flow is implemented yet.
- **The island is not wrapping the notch:** confirm the built-in display is selected in Appearance → Floating island. Automatic mode prefers a notched display; selecting an external display or a display macOS does not report as notched falls back to a floating panel below the menu bar.
- **Hover reveal is not responding:** check that Reveal when pointer enters the notch is enabled and move the pointer into the top-center notch band (the very top of the menu bar on non-notched displays). If a modal picker, mirror preview, text editor, or permission prompt is active, dismissal is paused until it finishes.
- **Music or Spotify does not connect:** XNotch checks running players automatically; if playback still is not detected, press Connect to open the player and request Automation access, then confirm XNotch under System Settings → Privacy & Security → Automation. Use the player picker in Media to switch between installed players. A failed check re-enables Connect with the error message.
- **Timer completion:** completion appears the next time the timer screen or island refreshes; no system notification is sent.
- **Weather is unavailable:** switch Local-only mode off, enable weather, and enter valid latitude/longitude. Weather updates automatically every 20 minutes while XNotch is open, or press Refresh for an immediate request; the automatic toggle can be turned off. The last cached result remains available offline.
- **Camera access was denied:** enable camera access for XNotch in System Settings → Privacy & Security → Camera, then return and start preview again.

## Project map

```text
Sources/XNotchApp/       SwiftUI app, AppKit panel, hover engine, media adapters, timer, file shelf and menu-bar UI
Sources/XNotchCore/      Appearance, notch geometry, surface layout, timer and shelf persistence
Tests/XNotchCoreTests/   Core model, geometry, shelf, timer, and screenshot-library tests
docs/                    Permission, architecture, compatibility, roadmap, and screenshot assets
```

## Documentation

- [Privacy](PRIVACY.md)
- [Security](SECURITY.md)
- [Permissions matrix](docs/PERMISSIONS.md)
- [Architecture and module map](docs/ARCHITECTURE.md)
- [Compatibility](docs/COMPATIBILITY.md)
- [Roadmap and dependency inventory](docs/ROADMAP.md)
