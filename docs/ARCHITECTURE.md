# Architecture

```mermaid
flowchart LR
    User --> SwiftUI["XNotchApp · SwiftUI shell"]
    SwiftUI --> Surface["Floating island, hover reveal, and appearance"]
    SwiftUI --> Privacy["Privacy dashboard"]
    SwiftUI --> Timer["Countdown timer"]
    SwiftUI --> Shelf["Explicit local file shelf"]
    SwiftUI --> Screenshots["Manual screenshot shelf"]
    SwiftUI --> IslandControls["Media, files, clipboard, weather, timer, today tabs"]
    SwiftUI --> Weather["Opt-in weather screen"]
    SwiftUI --> System["System status"]
    SwiftUI --> Camera["Mirror"]
    Surface --> Panel["AppKit non-activating NSPanel"]
    Surface --> Core["XNotchCore · settings and geometry"]
    Timer --> Store["Persistent local deadline"]
    Shelf --> Core
    Screenshots --> ScreenshotStore["XNotchCore screenshot library · local index and undo"]
    IslandControls --> Hardware["Core Audio/IOKit, camera, EventKit, local clipboard"]
    IslandControls --> Music["Explicit Music.app automation adapter"]
    Weather --> Client["WeatherClient protocol"]
    Client --> Provider["Open-Meteo forecast and air quality · manual refresh"]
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
| Floating island | Shipped in this slice | Single-display, non-activating AppKit panel; optional top-center hover activation and configurable size |
| Notch control center | Shipped in this slice | Media, Files, Clipboard, Weather, Timer, and Today sections; screenshot capture to Desktop and local library |
| Media controls | Partial | Explicitly connected Music.app controls and metadata; requires macOS Automation permission |
| Countdown timer | Shipped in this slice | Presets, scrolling hr:min:sec duration picker, persistent deadline, in-app completion state |
| File shelf | Shipped in this slice | Explicit file references, local persistence, Finder/share/drag actions |
| Screenshot shelf | Shipped in this slice | Manual image import, local hashes/deduplication, favorites, rename, Quick Look, delete/undo; no automatic Desktop monitoring |
| Weather | Shipped, opt-in | Open-Meteo current conditions, five-day forecast, sun/wind details and AQI; manual refresh and local cache |
| System status | Partial | User-triggered default-output volume/mute and battery status; no HUD suppression |
| Mirror | Partial | Mirrored AVFoundation preview in a separate Quick Look-style panel; no effects, recording, or virtual camera |
| Calendar / Reminders | Partial | Explicit EventKit authorization, in-memory read-only upcoming events and incomplete reminders |
| XNotchCore | Shipped in this slice | Local surface settings, theme presets, geometry, timer model |
| XNotchThemeKit | Planned | Versioned themes, import validation, accessibility-aware styling |
| XNotchSurfaceKit | Planned | Non-activating notch and external-display surfaces |
| XNotchPrivacy / Permissions | Basic UI only | Policy display today; permission brokers are future work |
| SystemHUD, advanced Camera, Weather automation, WindowManagement | Not implemented | Isolated optional feature modules |
| Extensions / Diagnostics | Not implemented | No extension runtime or diagnostics upload |

Weather uses an injectable `WeatherClient` protocol and is the only network boundary. It remains blocked in local-only mode and updates only on manual refresh. Music automation is restricted to Music.app and starts only after an explicit Connect action. The standard island uses `NSScreen.visibleFrame`; hover mode uses the main display's frame for top-center positioning and does not use private notch geometry APIs.
