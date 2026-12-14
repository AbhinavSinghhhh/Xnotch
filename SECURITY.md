# Security

## Threat model and current boundary

XNotch is a local SwiftUI application. It has one narrow optional network boundary for user-triggered Open-Meteo weather, an on-device camera preview, and a user-triggered screenshot capture; no third-party dependency, extension runtime, shell execution, or privileged helper is included. Its floating surface is an app-owned non-activating `NSPanel`; it does not inspect or control other applications. Core Audio controls affect only the default output device and are used from the explicit System screen. Theme imports are size-limited, version-checked JSON. User preferences, selected file paths, weather cache, and a timer deadline are local settings. The file shelf is explicit-selection-only and never deletes originals.
The notch control center is local-first. Clipboard history is off by default; when enabled it polls for changed plain text once per second, retains at most 10 entries of up to 4,000 characters in local preferences, and never logs or transmits that content. Monitoring stops on quit and must be re-enabled after restart. Music controls are limited to the Apple Music app, require an explicit Connect action and macOS Automation permission, and are not polled until connected. Screenshot capture requires an explicit button press and Screen Recording permission; it saves one display image to Desktop, adds its path to Files, and copies it into the local screenshot library, excluding XNotch's own windows. The permission is not requested until that action. Calendar and Reminders actions remain read-only and permission-gated. Weather requests require local-only to be disabled and a user-triggered refresh; they request forecast and air-quality details from Open-Meteo. Approximate location is a separate one-shot user action with kilometer-level desired accuracy and coordinates rounded to two decimals before local storage.

The Swift package currently declares no special entitlements and is not App Sandbox-hardened. This is a development package, not a signed/notarized distribution. The file shelf stores absolute paths; before sandboxed distribution, replace those paths with validated security-scoped bookmarks or app-managed copies. Before release, inspect the generated app's entitlements, signing identity, hardened runtime configuration, and notarization result.

## Extension and update policy

There is no extension system or updater in this build. Future extensions must be local, versioned, disabled by default, and granted explicit capabilities; arbitrary remote code loading is out of scope. An updater must verify signed update metadata and document rollback and network behavior before adoption.

## Diagnostics and reporting

No diagnostics upload or crash reporting is included. Do not include private paths, filenames, event names, artwork, or other user content in future logs. To report a security issue, use the repository owner's private vulnerability reporting channel if available; avoid posting sensitive details in a public issue.
