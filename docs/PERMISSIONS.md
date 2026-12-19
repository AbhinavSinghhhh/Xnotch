# Permissions matrix

No privacy permissions are requested on first launch. Music or Spotify Automation, Camera, Screen Recording, Location Services, Calendar, and Reminders are requested only after the user activates the corresponding feature.

| Feature | Permission | Reason | Request timing | Current fallback/status |
|---|---|---|---|---|
| Core app and appearance preview | None | No protected resource needed | Never | Fully local UI |
| Hover reveal and notch layout | None (reads current pointer location and public screen geometry) | Detect pointer entry and wrap the physical notch; no Input Monitoring or Accessibility permission is requested | Pointer is polled only while hover mode is armed and XNotch is visible | Falls back below the menu bar on non-notched displays; user can pick another display |
| Media playback controls | Automation (Apple Music or Spotify) | Read current track details and send play/pause/previous/next commands | Auto-detects installed/running players from the local app list; Automation is requested only after the user presses Connect for the selected player (opening it if not running); after a successful grant, playback auto-checks every 5 seconds while XNotch runs | Connection errors re-show Connect per player; switching players resets the connection; no other apps are inspected |
| Notes scratchpad | None | Keep a short local scratchpad in app preferences | When the user types in Notes | Local only; copy/clear actions are user-triggered; no network use |
| File shelf | None (user-selected files only) | Keep references to items the user picks or drops | On explicit picker/drop action | Stores paths only; no folder scanning |
| System status | None | Read battery state and control default output volume on request | When the user opens System or changes a control | Unsupported audio controls are shown as unavailable; native HUD remains |
| Weather | Network; optional one-shot Location Services | Retrieve current conditions, five-day forecast, sun times, wind, and air-quality details for manually entered or user-requested approximate coordinates | Location is requested only after “Use approximate location”; weather networking requires Local-only mode off, weather enabled, valid coordinates, and either automatic updates (every 20 minutes while XNotch is open, toggle off for manual-only) or manual Refresh | User can keep manual coordinates; rounded coordinates are stored locally; denied location does not disable weather |
| Mirror | Camera | Live in-app mirror preview and explicit start/stop control | Only after the user presses Start Mirror in Mirror or the notch | Permission denied/revoked is shown; closing the notch dashboard stops its preview |
| Calendar | Calendar full access (EventKit) | Read events in the next 7 days | When the user presses Enable in Calendar or the notch | Denial is shown; XNotch does not write calendar data |
| Reminders | Reminders full access (EventKit) | Read incomplete reminders | When the user presses Enable in Calendar or the notch | Denial is shown; XNotch does not write or complete reminders |
| Window snapping | Accessibility | Move a selected window after a user action | When the user enables snapping | Not implemented |
| Screenshot shelf | User-selected file access through the open panel or drop | Copy only images the user explicitly chooses into local managed storage | On an explicit import or drop action | No Desktop watcher; unsupported files are rejected and errors are shown |
| Clipboard history | None (user opt-in; pasteboard text only) | Keep up to 10 recent text copies available in the notch | Disabled by default; monitor starts only when its explicit toggle is on and stops when XNotch quits or the user pauses it | Images/non-text are ignored; local history persists until individually removed or cleared |
| Bluetooth notices | Bluetooth | Show device connection state | When the user enables notices | Not implemented |
| Notch screenshot | Screen Recording | Save the main display to Desktop and add it to Files and the screenshot shelf | Only after the user presses Take Screenshot; macOS permission is requested then if needed | Permission failure is shown; manual screenshot import remains available |

Permission revocation must disable the dependent feature without preventing the menu-bar app from starting.
