# Compatibility

| Capability | macOS 14+ | macOS 27.2 SDK build | Apple Silicon | Intel | Notched Mac | External display |
|---|---|---|---|---|---|---|
| SwiftUI app and menu-bar shell | Targeted | Build environment | Expected; not hardware-smoke-tested | Expected; not hardware-smoke-tested | Supported as ordinary app UI | Supported as ordinary app UI |
| Floating island | Targeted | Build environment | Not hardware-smoke-tested | Not hardware-smoke-tested | Optional top-center hover reveal; panel does not inspect physical notch geometry | Appears on main display only |
| Appearance controls | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Applied to floating island | Applied to floating island |
| Countdown timer | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Same local timer state | Same local timer state |
| File shelf | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Picker/drop, local path metadata | Picker/drop, local path metadata |
| Weather | Targeted | Available | Network/location flows not hardware-tested | Network/location flows not hardware-tested | Manual coordinates or explicitly requested one-shot approximate location | Manual coordinates or explicitly requested one-shot approximate location |
| Music controls | Targeted | Available | Music app/Automation permission not hardware-tested | Same | Explicit Music.app connection only | Same |
| Clipboard history | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Opt-in plain-text only; 10-entry local history | Same |
| System status | Targeted | Available | Not hardware-smoke-tested | Not hardware-smoke-tested | Battery and default-output APIs where available | Device-dependent volume controls |
| Mirror | Targeted | Available | Camera hardware not tested | Camera hardware not tested | AVFoundation preview in a separate Quick Look-style panel; explicit camera permission | Same in-app preview |
| Notch screenshot | Targeted | Available | Screen Recording permission not hardware-tested | Screen Recording permission not hardware-tested | User-triggered capture to Desktop and local screenshot shelf | Main display capture |
| Calendar / Reminders | Targeted | Available | EventKit permission path not hardware-tested | EventKit permission path not hardware-tested | Explicit full access, read-only use | Same |
| Liquid Glass | Not implemented | Not implemented | N/A | N/A | N/A | N/A |
| Lock-screen surface | Not implemented | Not implemented | N/A | N/A | N/A | N/A |

The package deployment target is macOS 14. The current implementation does not rely on private APIs. It has not been manually verified on physical Apple Silicon or Intel systems, and should not be considered release-ready.
