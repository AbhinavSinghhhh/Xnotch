import AppKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers
import XNotchCore

struct AppShellView: View {
    @Binding var selectedSection: AppSection?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @EnvironmentObject private var timer: CountdownTimerStore
    @EnvironmentObject private var fileShelf: FileShelfStore
    @EnvironmentObject private var islandController: IslandPanelController
    @EnvironmentObject private var cameraController: CameraStudioController
    @EnvironmentObject private var eventKitController: EventKitController
    @AppStorage("surface.appearance") private var appearanceRawValue = AppearanceMode.system.rawValue

    private var preferredColorScheme: ColorScheme? {
        switch AppearanceMode(rawValue: appearanceRawValue) ?? .system {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(AppSection.allCases) { section in
                Button {
                    selectedSection = section
                } label: {
                    Label(section.title, systemImage: section.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(
                    selectedSection == section
                        ? Color.accentColor.opacity(0.16)
                        : Color.clear
                )
                .accessibilityAddTraits(selectedSection == section ? .isSelected : [])
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
            .navigationTitle("XNotch")
        } detail: {
            Group {
                switch selectedSection ?? .overview {
                case .overview:
                    OverviewView(selectedSection: $selectedSection)
                case .appearance:
                    AppearanceView()
                case .timers:
                    CountdownTimerView()
                case .fileShelf:
                    FileShelfView()
                case .screenshots:
                    ScreenshotShelfView()
                case .weather:
                    WeatherView()
                case .system:
                    SystemStatusView()
                case .camera:
                    CameraStudioView()
                case .calendar:
                    CalendarView()
                case .privacy:
                    PrivacyView()
                case .about:
                    AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button {
                        withAnimation {
                            columnVisibility = columnVisibility == .all ? .detailOnly : .all
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .help(columnVisibility == .all ? "Hide navigation sidebar" : "Show navigation sidebar")
                    .accessibilityLabel(columnVisibility == .all ? "Hide navigation sidebar" : "Show navigation sidebar")
                }
            }
        }
        .tint(Color(hex: ThemePreset.native.accentHex))
        .preferredColorScheme(preferredColorScheme)
        .onAppear {
            islandController.prepareForLaunch(
                timer: timer,
                shelf: fileShelf,
                camera: cameraController,
                eventKit: eventKitController
            )
        }
    }
}

struct OverviewView: View {
    @Binding var selectedSection: AppSection?
    @AppStorage("surface.preset") private var presetRawValue = ThemePreset.native.rawValue
    @AppStorage("surface.opacity") private var opacity = 0.96
    @AppStorage("privacy.localOnly") private var localOnly = true
    @AppStorage("weather.enabled") private var weatherEnabled = false
    @AppStorage("weather.autoRefresh") private var weatherAutoRefresh = true
    @EnvironmentObject private var timer: CountdownTimerStore
    @EnvironmentObject private var fileShelf: FileShelfStore
    @EnvironmentObject private var islandController: IslandPanelController
    @EnvironmentObject private var cameraController: CameraStudioController
    @EnvironmentObject private var eventKitController: EventKitController
    @EnvironmentObject private var screenshotLibrary: ScreenshotLibraryStore

    private var preset: ThemePreset {
        ThemePreset(rawValue: presetRawValue) ?? .native
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your Mac, at a glance.")
                            .font(.largeTitle.bold())
                        Text("A quiet home for the things you need most.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Button {
                        islandController.toggle(
                            timer: timer,
                            shelf: fileShelf,
                            camera: cameraController,
                            eventKit: eventKitController
                        )
                    } label: {
                        Label(
                            islandButtonTitle,
                            systemImage: islandController.isExpanded ? "eye.slash" : "rectangle.topthird.inset.filled"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                SurfacePreview(preset: preset, opacity: opacity)
                    .frame(maxWidth: .infinity)
                    .frame(height: 170)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 14)], spacing: 14) {
                    StatusCard(
                        title: "Weather & network",
                        detail: networkSummary,
                        symbol: localOnly || !weatherEnabled ? "wifi.slash" : "cloud.sun",
                        tint: .green
                    )
                    StatusCard(
                        title: "Permissions",
                        detail: "Requested only when you use Camera, Screenshots, Calendar, or Reminders",
                        symbol: "checkmark.shield",
                        tint: .blue
                    )
                    StatusCard(
                        title: "Local shelves",
                        detail: "\(fileShelf.files.count) file reference\(fileShelf.files.count == 1 ? "" : "s") · \(screenshotCountSummary)",
                        symbol: "internaldrive",
                        tint: .purple
                    )
                    StatusCard(
                        title: "Countdown",
                        detail: timer.isRunning ? "\(timer.formattedRemaining) remaining" : timer.hasFinished ? "Finished" : "Ready",
                        symbol: "timer",
                        tint: .orange
                    )
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Your XNotch features")
                            .font(.title2.weight(.semibold))
                        Spacer()
                        Text("Select a card to open its settings")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 12)], spacing: 12) {
                        ForEach(OverviewFeature.allCases) { feature in
                            OverviewFeatureCard(feature: feature) { section in
                                selectedSection = section
                            }
                        }
                    }
                }

                Label("Music, Mirror, screenshot capture, file drop, clipboard history, Weather, Timer, Notes, and Today are available directly from the notch. This overview and its shortcuts do not change the notch layout.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(30)
        }
    }

    private var networkSummary: String {
        if localOnly { return "Local-only mode · network blocked" }
        guard weatherEnabled else { return "Weather off · no requests" }
        return weatherAutoRefresh ? "Weather enabled · auto every 20 min" : "Weather enabled · manual refresh only"
    }

    private var screenshotCountSummary: String {
        guard let count = screenshotLibrary.snapshot?.records.count else { return "Screenshots loading" }
        return "\(count) screenshot\(count == 1 ? "" : "s")"
    }

    private var islandButtonTitle: String {
        if islandController.revealOnHover {
            if !islandController.isVisible { return "Show hover-activated island" }
            return islandController.isCollapsed ? "Open hover-activated island" : "Hide hover-activated island"
        }
        return islandController.isVisible ? "Hide floating island" : "Show floating island"
    }
}

private enum OverviewFeature: String, CaseIterable, Identifiable {
    case media
    case mirror
    case screenshots
    case files
    case clipboard
    case weather
    case timer
    case today
    case notes
    case system
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .media: "Music controls"
        case .mirror: "Mirror"
        case .screenshots: "Screenshots"
        case .files: "File shelf"
        case .clipboard: "Clipboard"
        case .weather: "Weather"
        case .timer: "Timer"
        case .today: "Today"
        case .notes: "Scratchpad"
        case .system: "System controls"
        case .privacy: "Privacy"
        }
    }

    var detail: String {
        switch self {
        case .media: "Apple Music & Spotify playback · on the notch"
        case .mirror: "On-device camera preview"
        case .screenshots: "Capture on demand · Desktop and local shelf"
        case .files: "Your added files · stored as local references"
        case .clipboard: "Optional local history · up to 10 copies"
        case .weather: "Optional forecast · auto every 20 min"
        case .timer: "Local countdown · hours, minutes, seconds"
        case .today: "Date, Calendar, and read-only Reminders"
        case .notes: "Local scratchpad · autosaves as you type"
        case .system: "Output volume, mute, and battery"
        case .privacy: "Network settings and permission status"
        }
    }

    var symbol: String {
        switch self {
        case .media: "music.note"
        case .mirror: "video"
        case .screenshots: "camera.viewfinder"
        case .files: "tray"
        case .clipboard: "doc.on.clipboard"
        case .weather: "cloud.sun"
        case .timer: "timer"
        case .today: "calendar"
        case .notes: "note.text"
        case .system: "slider.horizontal.3"
        case .privacy: "hand.raised"
        }
    }

    var destination: AppSection? {
        switch self {
        case .media, .clipboard, .notes: nil
        case .mirror: .camera
        case .screenshots: .screenshots
        case .files: .fileShelf
        case .weather: .weather
        case .timer: .timers
        case .today: .calendar
        case .system: .system
        case .privacy: .privacy
        }
    }
}

private struct OverviewFeatureCard: View {
    let feature: OverviewFeature
    let openSection: (AppSection) -> Void

    var body: some View {
        Group {
            if let destination = feature.destination {
                Button {
                    openSection(destination)
                } label: {
                    cardContent(isNavigable: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens \(feature.title)")
            } else {
                cardContent(isNavigable: false)
            }
        }
    }

    private func cardContent(isNavigable: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: feature.symbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(.tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(feature.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(feature.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if isNavigable {
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.primary.opacity(0.05))
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct AppearanceView: View {
    @AppStorage("surface.appearance") private var appearanceRawValue = AppearanceMode.system.rawValue
    @AppStorage("surface.preset") private var presetRawValue = ThemePreset.native.rawValue
    @AppStorage("surface.opacity") private var opacity = 0.96
    @AppStorage("surface.glassIntensity") private var glassIntensity = 0.65
    @AppStorage("surface.cornerRadius") private var cornerRadius = 28.0
    @AppStorage("surface.reducedMotion") private var reducedMotion = false
    @AppStorage("surface.themeName") private var themeName = "My Theme"
    @AppStorage("surface.revealOnHover") private var revealOnHover = false
    @AppStorage("surface.hoverDismissDelay") private var hoverDismissDelay = 3.0
    @AppStorage("surface.width") private var surfaceWidth = 360.0
    @AppStorage("surface.height") private var surfaceHeight = 78.0
    @EnvironmentObject private var islandController: IslandPanelController
    @EnvironmentObject private var timer: CountdownTimerStore
    @EnvironmentObject private var fileShelf: FileShelfStore
    @EnvironmentObject private var cameraController: CameraStudioController
    @EnvironmentObject private var eventKitController: EventKitController
    @State private var themeStatus: String?

    private let maximumThemeFileSize = 64 * 1024

    private var preset: ThemePreset {
        ThemePreset(rawValue: presetRawValue) ?? .native
    }

    var body: some View {
        Form {
            Section("Live preview") {
                SurfacePreview(preset: preset, opacity: opacity)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            Section("Appearance") {
                Picker("Mode", selection: $appearanceRawValue) {
                    Text("System").tag(AppearanceMode.system.rawValue)
                    Text("Light").tag(AppearanceMode.light.rawValue)
                    Text("Dark").tag(AppearanceMode.dark.rawValue)
                }
                Picker("Preset", selection: $presetRawValue) {
                    ForEach(ThemePreset.allCases) { item in
                        Text(item.title).tag(item.rawValue)
                    }
                }
                Slider(value: $opacity, in: 0.35...1) {
                    Text("Opacity")
                } minimumValueLabel: {
                    Text("35%")
                } maximumValueLabel: {
                    Text("100%")
                }
                LabeledContent("Opacity", value: "\(Int(opacity * 100))%")
                Slider(value: $glassIntensity, in: 0...1)
                LabeledContent("Glass material strength", value: "\(Int(glassIntensity * 100))%")
                Slider(value: $cornerRadius, in: 12...48)
                LabeledContent("Corner radius", value: "\(Int(cornerRadius)) pt")
                Toggle("Reduce animation", isOn: $reducedMotion)
            }

            Section("Floating island") {
                Picker(
                    "Display",
                    selection: Binding(
                        get: { islandController.selectedDisplayUUID },
                        set: { islandController.selectDisplay(uuid: $0) }
                    )
                ) {
                    Text("Automatic (prefer notched display)").tag("")
                    ForEach(islandController.displayOptions) { option in
                        Text(option.hasPhysicalNotch ? "\(option.name) · Notch" : option.name)
                            .tag(option.id)
                    }
                }
                LabeledContent("Active display", value: islandController.activeDisplayName)
                Label(
                    islandController.attachedToTopEdge
                        ? "Wraps the hardware notch and stays attached to the top edge."
                        : "No hardware notch here; the island floats just below the menu bar.",
                    systemImage: islandController.attachedToTopEdge ? "rectangle.topthird.inset.filled" : "menubar.rectangle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Toggle("Reveal when pointer enters the notch", isOn: $revealOnHover)
                    .onChange(of: revealOnHover) { _, enabled in
                        islandController.setRevealOnHover(
                            enabled,
                            timer: timer,
                            shelf: fileShelf,
                            camera: cameraController,
                            eventKit: eventKitController
                        )
                    }
                Text(islandController.attachedToTopEdge
                     ? "Arms the island behind the hardware notch. Move the pointer onto the notch—or drop files there—to open it. Turn this off to keep the compact island visible."
                     : "Arms the island behind a small top-center target. Move the pointer there—or drop files there—to open it. Turn this off to keep the compact island visible.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(value: $hoverDismissDelay, in: 1...10, step: 1) {
                    Text("Keep visible after pointer leaves")
                } minimumValueLabel: {
                    Text("1 sec")
                } maximumValueLabel: {
                    Text("10 sec")
                }
                .disabled(!revealOnHover)
                LabeledContent("Stay visible after pointer leaves", value: "\(Int(hoverDismissDelay)) sec")
                Text("Moving the pointer back over the island during this delay keeps it open.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(value: $surfaceWidth, in: 240...600, step: 10) {
                    Text("Width")
                } minimumValueLabel: {
                    Text("240")
                } maximumValueLabel: {
                    Text("600")
                }
                .onChange(of: surfaceWidth) { _, width in
                    islandController.updateSurfaceSize(width: width, height: surfaceHeight)
                }
                LabeledContent("Width", value: "\(Int(surfaceWidth)) pt")
                Slider(value: $surfaceHeight, in: 48...160, step: 2) {
                    Text("Height")
                } minimumValueLabel: {
                    Text("48")
                } maximumValueLabel: {
                    Text("160")
                }
                .onChange(of: surfaceHeight) { _, height in
                    islandController.updateSurfaceSize(width: surfaceWidth, height: height)
                }
                LabeledContent("Height", value: "\(Int(surfaceHeight)) pt")
                Text("Compact height. On a notched display the island automatically grows just enough to wrap the housing and keep its header controls clear of it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Theme files") {
                TextField("Theme name", text: $themeName)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Import…", systemImage: "square.and.arrow.down") {
                        importTheme()
                    }
                    Button("Export…", systemImage: "square.and.arrow.up") {
                        exportTheme()
                    }
                }
                Text("Versioned JSON contains appearance settings only—not files, paths, or other private data.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let themeStatus {
                    Text(themeStatus)
                        .font(.callout)
                        .foregroundStyle(themeStatus.hasPrefix("Failed") ? Color.orange : Color.secondary)
                        .textSelection(.enabled)
                }
            }

            Section {
                Label("Material strength adjusts a subtle system material overlay. Native Liquid Glass styling is not applied in this build.", systemImage: "sparkles")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Appearance")
        .padding(.horizontal, 18)
    }

    private func exportTheme() {
        do {
            let settings = SurfaceSettings(
                appearance: AppearanceMode(rawValue: appearanceRawValue) ?? .system,
                preset: ThemePreset(rawValue: presetRawValue) ?? .native,
                opacity: opacity,
                glassIntensity: glassIntensity,
                cornerRadius: cornerRadius,
                reducedMotion: reducedMotion
            )
            let document = try ThemeDocument(name: themeName, settings: settings)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(document)
            guard data.count <= maximumThemeFileSize else {
                themeStatus = "Failed: exported theme exceeds the 64 KiB safety limit."
                return
            }

            let panel = NSSavePanel()
            panel.title = "Export XNotch Theme"
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "XNotch Theme.xnotch-theme.json"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            themeStatus = "Theme exported."
        } catch {
            themeStatus = "Failed to export theme: \(error.localizedDescription)"
        }
    }

    private func importTheme() {
        let panel = NSOpenPanel()
        panel.title = "Import XNotch Theme"
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let size = attributes[.size] as? NSNumber,
                  size.intValue <= maximumThemeFileSize else {
                themeStatus = "Failed: theme file exceeds the 64 KiB safety limit."
                return
            }
            let data = try Data(contentsOf: url)
            let document = try JSONDecoder().decode(ThemeDocument.self, from: data)

            themeName = document.name
            appearanceRawValue = document.settings.appearance.rawValue
            presetRawValue = document.settings.preset.rawValue
            opacity = document.settings.opacity
            glassIntensity = document.settings.glassIntensity
            cornerRadius = document.settings.cornerRadius
            reducedMotion = document.settings.reducedMotion
            themeStatus = "Theme imported."
        } catch {
            themeStatus = "Failed to import theme: \(error.localizedDescription)"
        }
    }
}

struct PrivacyView: View {
    @EnvironmentObject private var cameraController: CameraStudioController
    @EnvironmentObject private var eventKitController: EventKitController
    @EnvironmentObject private var screenshotLibrary: ScreenshotLibraryStore
    @AppStorage("privacy.localOnly") private var localOnly = true
    @AppStorage("weather.enabled") private var weatherEnabled = false
    @AppStorage("weather.autoRefresh") private var weatherAutoRefresh = true
    @AppStorage("privacy.weather.lastRequest") private var lastWeatherRequest = 0.0
    @AppStorage("privacy.weather.status") private var weatherStatus = "Never requested"

    private var weatherNetworkStatus: String {
        if localOnly { return "Blocked by local-only mode" }
        guard weatherEnabled else { return "Disabled" }
        return weatherAutoRefresh ? "Enabled · auto every 20 min" : "Enabled · manual refresh only"
    }

    private var weatherActivity: String {
        guard lastWeatherRequest > 0 else { return "None" }
        let timestamp = Date(timeIntervalSince1970: lastWeatherRequest)
            .formatted(date: .omitted, time: .shortened)
        return "\(weatherStatus) · \(timestamp)"
    }

    var body: some View {
        Form {
            Section {
                Toggle("Local-only mode", isOn: $localOnly)
                    .font(.headline)
                Text("Local-only mode blocks weather requests. Weather is otherwise disabled until you enable it. Once enabled, XNotch auto-updates every 20 minutes while it is open unless you turn off automatic updates; manual Refresh always remains available.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Activity") {
                PrivacyRow(title: "Network access", detail: weatherNetworkStatus, symbol: "network.slash")
                PrivacyRow(title: "Analytics and telemetry", detail: "Not included", symbol: "chart.bar.xaxis")
                PrivacyRow(title: "Music Automation", detail: "Music & Spotify · auto-checks after Connect; Connect if not detected", symbol: "music.note")
                PrivacyRow(title: "Camera", detail: cameraController.permissionDescription, symbol: "camera")
                PrivacyRow(title: "Microphone", detail: "No access requested", symbol: "mic.slash")
                PrivacyRow(
                    title: "Screen recording",
                    detail: CGPreflightScreenCaptureAccess() ? "Allowed" : "Not granted; requested only when you capture",
                    symbol: "record.circle"
                )
                PrivacyRow(title: "Calendar", detail: eventKitController.calendarPermissionDescription, symbol: "calendar")
                PrivacyRow(title: "Reminders", detail: eventKitController.reminderPermissionDescription, symbol: "checklist")
                PrivacyRow(title: "Files", detail: "Explicit shelf items only", symbol: "folder")
                PrivacyRow(title: "Screenshots", detail: "User-triggered captures go to Desktop, Files, and the local screenshot shelf", symbol: "photo")
                PrivacyRow(title: "Weather network", detail: weatherNetworkStatus, symbol: "cloud")
                PrivacyRow(title: "Last weather request", detail: weatherActivity, symbol: "clock")
            }

            Section("Local storage") {
                Text("Preferences, timer state, and file shelf paths use local app preferences. Captured screenshots are saved to Desktop and copied to the local shelf at \(screenshotLibrary.storageLocation). XNotch does not watch Desktop folders, upload images, or read files from the ordinary file shelf.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Privacy")
        .padding(.horizontal, 18)
    }
}

struct AboutView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "sparkle")
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(Color(hex: ThemePreset.native.accentHex))
            Text("XNotch").font(.largeTitle.bold())
            Text("A privacy-first surface for macOS.")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("Development build · 3.0.0")
                .font(.callout.monospaced())
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(36)
        .navigationTitle("About")
    }
}

struct MenuBarView: View {
    @Binding var selectedSection: AppSection?
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var timer: CountdownTimerStore
    @EnvironmentObject private var fileShelf: FileShelfStore
    @EnvironmentObject private var islandController: IslandPanelController
    @EnvironmentObject private var clipboardHistory: ClipboardHistoryStore
    @EnvironmentObject private var cameraController: CameraStudioController
    @EnvironmentObject private var eventKitController: EventKitController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkle")
                    .font(.title2)
                    .foregroundStyle(Color(hex: ThemePreset.native.accentHex))
                VStack(alignment: .leading, spacing: 2) {
                    Text("XNotch").font(.headline)
                    Text("Local and ready").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Circle().fill(.green).frame(width: 8, height: 8)
                    .accessibilityLabel("Privacy status: local")
            }
            Divider()
            Button("Open XNotch") {
                openWindow(id: "main")
            }
            .keyboardShortcut("o")
            Button(islandButtonTitle) {
                islandController.toggle(
                    timer: timer,
                    shelf: fileShelf,
                    camera: cameraController,
                    eventKit: eventKitController
                )
            }
            .keyboardShortcut("i")
            Toggle(
                "Clipboard history (up to 10)",
                isOn: Binding(
                    get: { clipboardHistory.isEnabled },
                    set: { clipboardHistory.setEnabled($0) }
                )
            )
            Text(clipboardHistory.status)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("File Shelf") {
                selectedSection = .fileShelf
                openWindow(id: "main")
            }
            Button("Weather") {
                selectedSection = .weather
                openWindow(id: "main")
            }
            Button("System Status") {
                selectedSection = .system
                openWindow(id: "main")
            }
            Button("Mirror") {
                selectedSection = .camera
                openWindow(id: "main")
            }
            Button("Calendar & Reminders") {
                selectedSection = .calendar
                openWindow(id: "main")
            }
            Button("Timers") {
                selectedSection = .timers
                openWindow(id: "main")
            }
            Button("Privacy Dashboard") {
                selectedSection = .privacy
                openWindow(id: "main")
            }
            Button("Quit XNotch") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(14)
        .frame(width: 240)
    }

    private var islandButtonTitle: String {
        if islandController.revealOnHover {
            if !islandController.isVisible { return "Show Hover-Activated Island" }
            return islandController.isCollapsed ? "Open Hover-Activated Island" : "Hide Hover-Activated Island"
        }
        return islandController.isVisible ? "Hide Floating Island" : "Show Floating Island"
    }
}

private struct StatusCard: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct PrivacyRow: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        LabeledContent {
            Label(detail, systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.secondary)
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}

private struct SurfacePreview: View {
    let preset: ThemePreset
    let opacity: Double

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: preset.accentHex).opacity(0.22),
                            Color(nsColor: .windowBackgroundColor),
                            Color(hex: preset.accentHex).opacity(0.10)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            VStack(spacing: 14) {
                Capsule()
                    .fill(.black.opacity(opacity))
                    .overlay {
                        HStack(spacing: 10) {
                            Image(systemName: "waveform")
                                .foregroundStyle(Color(hex: preset.accentHex))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Your surface").font(.subheadline.weight(.semibold))
                                Text("A little more room to breathe").font(.caption2).foregroundStyle(.white.opacity(0.7))
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "play.fill").font(.caption)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                    }
                    .frame(width: 330, height: 66)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
                Text("Appearance preview")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview of the XNotch surface using the \(preset.title) theme")
    }
}

extension Color {
    init(hex: String) {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0x8C7BFF
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}
