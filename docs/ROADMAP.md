# Roadmap and inventory

## Shipped in 2.1.0 development slice

- SwiftUI app window and menu-bar entry.
- Floating island on the main display with theme and appearance controls.
- Optional top-center hover-to-reveal mode and user-configurable island width/height.
- Local file shelf with explicit add, duplicate suppression, Finder reveal, share, drag-out, and remove (absolute-path storage; sandbox support remains future work).
- Persistent countdown timer with presets, custom duration, and in-app completion state.
- Optional manual-coordinate weather with a narrow Open-Meteo client and expiring local cache.
- User-triggered default-output volume controls and on-demand battery status where hardware supports them.
- In-app mirrored camera preview with explicit permission and no frame persistence.
- Versioned appearance theme import/export with bounded local JSON validation.
- EventKit upcoming events and incomplete reminders, queried only after separate permission grants and read-only in XNotch.
- Manual screenshot shelf with app-managed local copies, deduplication, recovery, rename/favorites, Quick Look, multi-select, and undo. No automatic screenshot detection or Desktop monitoring.
- Basic privacy dashboard and local-only status.
- Core model, geometry, shelf, timer, and screenshot-library unit tests.

## Experimental

- Theme export/import, per-display configuration, notch-aware geometry, and event-driven system integrations remain unimplemented.

## Optional, planned

- Native notch-aware surfaces and per-display configuration beyond the current generic top-center hover target.
- Privacy/permission service boundary.
- Native HUD replacement and media adapters with documented fallbacks.
- Automatic screenshot detection/import history and configurable retention/cleanup.
- Camera effects/segmentation and richer event/reminder alerts.
- User-triggered window snapping.

## Future

- Safe, capability-based local extension boundary.
- Theme export/import, settings reset/migration, and diagnostics.
- Signed and notarized release process; optional verified updater only after its privacy model is documented.

## Dependency and license inventory

| Dependency | Version | License | Purpose |
|---|---|---|---|
| Apple Swift standard libraries, SwiftUI, AppKit, Foundation | Installed macOS SDK | Apple platform SDK terms | App shell, persistence, native UI |
| Third-party packages | None | N/A | No external code is included |

No dependency license scanning has been needed for this dependency-free slice. Re-evaluate the inventory whenever a package is added.
