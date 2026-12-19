# Architecture

```mermaid
flowchart LR
    User --> SwiftUI["XNotchApp · SwiftUI shell"]
    SwiftUI --> Surface["Notch-aware floating island, hover engine, and appearance"]
    SwiftUI --> Privacy["Privacy dashboard"]
    SwiftUI --> Timer["Countdown timer"]
    SwiftUI --> Shelf["Explicit local file shelf"]
    SwiftUI --> Screenshots["Manual screenshot shelf"]
    SwiftUI --> IslandControls["Media, files, clipboard, weather, timer, today, and notes tabs"]
    SwiftUI --> Weather["Opt-in weather screen"]
    SwiftUI --> System["System status"]
    SwiftUI --> Camera["Mirror"]
    Surface --> Panel["AppKit non-activating NSPanel"]
    Surface --> Notch["Public NSScreen notch geometry"]
    Surface --> Core["XNotchCore · settings, layout, and geometry"]
    Timer --> Store["Persistent local deadline"]
    Shelf --> Core
    Screenshots --> ScreenshotStore["XNotchCore screenshot library · local index and undo"]
    IslandControls --> Hardware["Core Audio/IOKit, camera, EventKit, local clipboard, local notes"]
    IslandControls --> Music["Auto-checking Music or Spotify adapter · explicit Connect grant"]
    Weather --> Client["WeatherClient protocol"]
    Client --> Provider["Open-Meteo forecast and air quality · 20-min auto + manual refresh"]
    Weather --> Cache["Local 30-minute cache"]
    System --> Hardware["Core Audio and IOKit power-source APIs"]
    Camera --> AVF["AVFoundation preview session · no frame storage"]
    Core --> Preferences["Local app preferences"]
    Privacy --> Policy["Declared local/network/permission state"]
```

## Module map

| Area | Status | Responsibility |
|---|---|---|
| XNotchApp | Shipped in this slice | SwiftUI window and menu-bar entry |
| Floating island | Shipped in this slice | Non-activating AppKit panel; hardware notch-aware layout from public `NSScreen` safe-area and auxiliary menu-bar areas; persisted display selection and automatic fallback below the menu bar; pointer-polled hover engine with a collapsed, compact, and dashboard presentation state machine |
| Notch control center | Shipped in this slice | Media, Files, Clipboard, Weather, Timer, Today, and Notes sections; responsive notch-wing chrome, narrow-width media/timer layouts, screenshot capture to Desktop and local library |
| Media controls | Partial | Apple Music or Spotify installed/running-player auto-detection, a 5-second auto-check loop after explicit Connect and macOS Automation grant, Connect fallback when playback is not detected, metadata and transport controls; no queue/search |
| Notes scratchpad | Shipped in this slice | Local-only text stored in app preferences with copy, clear, and a character limit |
| Countdown timer | Shipped in this slice | Presets, scrolling hr:min:sec duration picker, persistent deadline, in-app completion state |
| File shelf | Shipped in this slice | Explicit file references, local persistence, Finder/share/drag actions |
| Screenshot shelf | Shipped in this slice | Manual image import, local hashes/deduplication, favorites, rename, Quick Look, delete/undo; no automatic Desktop monitoring |
| Weather | Shipped, opt-in | Open-Meteo current conditions, five-day forecast, sun/wind details and AQI; shared 20-minute auto-refresh (toggle off for manual-only), manual refresh, and local cache |
| System status | Partial | User-triggered default-output volume/mute and battery status; no HUD suppression |
| Mirror | Partial | Mirrored AVFoundation preview in a separate Quick Look-style panel; no effects, recording, or virtual camera |
| Calendar / Reminders | Partial | Explicit EventKit authorization, in-memory read-only upcoming events and incomplete reminders |
| XNotchCore | Shipped in this slice | Local surface settings, theme presets, `NotchDisplayGeometry`/`IslandLayout`/`NotchIslandGeometry`, timer model, shelf and screenshot models |
| XNotchThemeKit | Planned | Versioned themes, import validation, accessibility-aware styling |
| XNotchSurfaceKit | Planned | Non-activating notch and external-display surfaces |
| XNotchPrivacy / Permissions | Basic UI only | Policy display today; permission brokers are future work |
| SystemHUD, advanced Camera, Weather automation, WindowManagement | Not implemented | Isolated optional feature modules |
| Extensions / Diagnostics | Not implemented | No extension runtime or diagnostics upload |

Weather uses an injectable `WeatherClient` protocol and is the only network boundary. A shared `WeatherStore` owns cached conditions, manual Refresh, and a timer that evaluates `WeatherAutoRefreshPolicy` while XNotch runs; requests stay blocked unless weather is enabled, Local-only mode is off, automatic updates are on (or the user presses Refresh), valid coordinates exist, and the 20-minute interval has elapsed. Music automation is restricted to the selected Apple Music or Spotify bundle: before Connect it only checks the local running-application list, and Apple Events begin only after an explicit Connect action and Automation grant; the controller then auto-checks playback every 5 seconds and re-shows Connect when detection or access fails. The island derives the physical housing rectangle from public `NSScreen.safeAreaInsets` and the left/right auxiliary menu-bar areas, then attaches the panel to the top edge with the notch band reserved; displays without a housing fall back to `visibleFrame` just below the menu bar. Hover reveal polls `NSEvent.mouseLocation` at 30 Hz only while hover mode is armed and visible, suspending during text editing, held mouse buttons, modal panels, and picker/capture/permission flows. No private notch or display APIs are used.
