# Compatibility

| Capability | macOS 14+ | macOS 27.2 SDK build | Apple Silicon | Intel | Notched Mac | External display |
|---|---|---|---|---|---|---|
| SwiftUI app and menu-bar shell | Targeted | Build environment | Expected; not hardware-smoke-tested | Expected; not hardware-smoke-tested | Supported as ordinary app UI | Supported as ordinary app UI |
| Floating island | Targeted | Build environment | Expected; layout snapshots rendered on Apple Silicon | Not hardware-smoke-tested | Hardware notch geometry from public `NSScreen` safe-area and auxiliary menu-bar APIs; notch-band hover trigger; wing controls when space allows | Selectable display; floats below the menu bar with rounded corners; hover trigger at top center |
| Display selection | Targeted | Build environment | Auto-prefers notched display; persisted per display UUID | Expected; not hardware-smoke-tested | Renders on chosen display and reacts to display changes | Selectable from Appearance |
| Appearance controls | Targeted | Available | Layout snapshots rendered on Apple Silicon | Not hardware-smoke-tested | Applied to floating island | Applied to floating island |
| Countdown timer | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Same local timer state | Same local timer state |
| File shelf | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Picker/drop, local path metadata | Picker/drop, local path metadata |
| Weather | Targeted | Available | Automatic 20-minute refresh, manual Refresh, and network/location paths not hardware-tested | Automatic 20-minute refresh and network/location paths not hardware-tested | Manual coordinates or explicitly requested one-shot approximate location; auto-refresh every 20 minutes while open (toggle off for manual-only) | Manual coordinates or explicitly requested one-shot approximate location; auto-refresh every 20 minutes while open (toggle off for manual-only) |
| Media controls | Targeted | Available | Media adapter built with auto-detect/auto-check; Music/Spotify Automation permission not hardware-tested | Expected; not hardware-smoke-tested | Installed/running-player detection, 5-second playback auto-check after Connect, Connect fallback for Apple Music or Spotify | Same |
| Notes scratchpad | Targeted | Available | Local preferences only | Expected; not hardware-smoke-tested | 20,000-character local pad with copy/clear | Same |
| Clipboard history | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Opt-in plain-text only; 10-entry local history | Same |
| System status | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Battery and default-output APIs where available | Device-dependent volume controls |
| Mirror | Targeted | Available | Camera hardware not tested | Camera hardware not tested | AVFoundation preview in a separate Quick Look-style panel; explicit camera permission | Same in-app preview |
| Notch screenshot | Targeted | Available | Screen Recording permission not hardware-tested | Screen Recording permission not hardware-tested | User-triggered capture to Desktop and local screenshot shelf | Main display capture |
| Calendar / Reminders | Targeted | Available | EventKit permission path not hardware-tested | EventKit permission path not hardware-tested | Explicit full access, read-only use | Same |
| Liquid Glass | Not implemented | Not implemented | N/A | N/A | N/A | N/A |
| Lock-screen surface | Not implemented | Not implemented | N/A | N/A | N/A | N/A |

The package deployment target is macOS 14. The current implementation does not rely on private APIs. Notch and display geometry come from public `NSScreen` properties; hover reveal uses `NSEvent.mouseLocation`. Layout output was rendered in-process on this build machine's notched built-in display, but pointer-driven hover behavior and external-display layouts have not been manually smoke-tested on every hardware combination. Intel systems and macOS versions below the current SDK have not been verified, and this build should not be considered release-ready.
