# Roadmap and inventory

## Shipped in 3.0.0 development slice

- Hardware notch-aware geometry derived from public `NSScreen.safeAreaInsets` and auxiliary menu-bar areas, with a fallback below the menu bar on displays without a housing and unit-tested layouts in `XNotchCore`.
- Persisted display selection, automatic preference for a notched display, and re-resolution after display configuration changes.
- Hover engine rebuilt on pointer-location polling around a collapsed/compact/dashboard presentation state machine, with a notch-band trigger, configurable dismissal delay, and suspension during modal pickers, mirror preview, text editing, held mouse buttons, capture, location lookup, and media connection flows.
- Notch-aligned island chrome: the surface attaches flush to the top edge, reserves the notch band, puts the brand and window controls in the wings when they fit, and falls back to a responsive header below the housing when they do not. Media card and timer layouts adapt to narrow widths.
- Explicit Apple Music and Spotify media adapters with installed/running-player detection, a running-player preference, a player picker, automatic playback/position checks every 5 seconds after the first Connect grant, a Connect fallback when playback is not detected or access fails, metadata, progress, and transport controls; selected player persisted locally.
- Local Notes scratchpad in the notch dashboard with copy, clear, and a 20,000-character limit.
- SwiftUI app window and menu-bar entry.
- Local file shelf with explicit add, duplicate suppression, Finder reveal, share, drag-out, and remove (absolute-path storage; sandbox support remains future work).
- Persistent countdown timer with presets, custom duration, and in-app completion state.
- Optional manual-coordinate weather with a narrow Open-Meteo client, shared 20-minute automatic refresh while XNotch is open (toggleable off for manual-only), manual Refresh, and an expiring local cache.
- User-triggered default-output volume controls and on-demand battery status where hardware supports them.
- In-app mirrored camera preview with explicit permission and no frame persistence.
- Versioned appearance theme import/export with bounded local JSON validation.
- EventKit upcoming events and incomplete reminders, queried only after separate permission grants and read-only in XNotch.
- Manual screenshot shelf with app-managed local copies, deduplication, recovery, rename/favorites, Quick Look, multi-select, and undo. No automatic screenshot detection or Desktop monitoring.
- Privacy dashboard and local-only status.
- Core model, notch geometry/layout, shelf, timer, and screenshot-library unit tests.

## Experimental

- Lock-screen surfaces, simultaneous independent per-display layouts, and event-driven system integrations remain unimplemented.

## Optional, planned

- Independent notch surfaces with per-display configuration (for example, one layout on a notched built-in display and another on an external monitor projected at the same time).
- Privacy/permission service boundary.
- Native HUD replacement and broader media adapters (for example, browser or VLC playback) with documented fallbacks.
- Automatic screenshot detection/import history and configurable retention/cleanup.
- Camera effects/segmentation and richer event/reminder alerts.
- User-triggered window snapping.

## Future

- Safe, capability-based local extension boundary.
- Settings reset/migration and local diagnostics export.
- Signed and notarized release process; optional verified updater only after its privacy model is documented.

## Dependency and license inventory

| Dependency | Version | License | Purpose |
|---|---|---|---|
| Apple Swift standard libraries, SwiftUI, AppKit, Foundation | Installed macOS SDK | Apple platform SDK terms | App shell, persistence, native UI |
| Third-party packages | None | N/A | No external code is included |

No dependency license scanning has been needed for this dependency-free slice. Re-evaluate the inventory whenever a package is added.
