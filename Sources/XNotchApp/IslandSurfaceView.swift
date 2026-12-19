import AppKit
import SwiftUI
import Network
@preconcurrency import CoreLocation
import ScreenCaptureKit
import UniformTypeIdentifiers
import XNotchCore

private enum IslandPage: String, CaseIterable, Identifiable {
    case media
    case files
    case clipboard
    case weather
    case timer
    case today
    case notes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .media: "Media"
        case .files: "Files"
        case .clipboard: "Clipboard"
        case .weather: "Weather"
        case .timer: "Timer"
        case .today: "Today"
        case .notes: "Notes"
        }
    }

    var symbol: String {
        switch self {
        case .media: "play.rectangle"
        case .files: "tray"
        case .clipboard: "clipboard"
        case .weather: "cloud.sun"
        case .timer: "timer"
        case .today: "calendar"
        case .notes: "note.text"
        }
    }
}

struct IslandSurfaceView: View {
    @ObservedObject var panel: IslandPanelController
    @ObservedObject var timer: CountdownTimerStore
    @ObservedObject var shelf: FileShelfStore
    @ObservedObject var camera: CameraStudioController
    @ObservedObject var eventKit: EventKitController
    @ObservedObject var clipboardHistory: ClipboardHistoryStore
    @ObservedObject var screenshotLibrary: ScreenshotLibraryStore
    let onHide: () -> Void

    @StateObject private var audio = AudioOutputController()
    @ObservedObject var music: MusicMediaController
    @StateObject private var network = IslandNetworkStatus()
    @ObservedObject private var weather = WeatherStore.shared
    @StateObject private var location = ApproximateWeatherLocation()
    @State private var page: IslandPage = .media
    @State private var batteryStatus: BatteryStatus?
    @State private var timerHours = 0
    @State private var timerMinutes = 5
    @State private var timerSeconds = 0
    @State private var clipboardText: String?
    @State private var clipboardWasTruncated = false
    @State private var isDropTargeted = false
    @State private var isCapturingScreenshot = false
    @State private var screenshotStatus: String?
    @State private var screenshotAlertMessage: String?
    @AppStorage("privacy.localOnly") private var localOnly = true
    @AppStorage("weather.enabled") private var weatherEnabled = false
    @AppStorage("surface.preset") private var presetRawValue = ThemePreset.native.rawValue
    @AppStorage("surface.opacity") private var opacity = 0.96
    @AppStorage("surface.cornerRadius") private var cornerRadius = 28.0
    @AppStorage("surface.glassIntensity") private var glassIntensity = 0.65
    @AppStorage("surface.reducedMotion") private var reduceMotion = false
    @AppStorage("notes.text") private var noteText = ""
    @State private var noteCopyStatus: String?

    private let notesCharacterLimit = 20_000

    private var preset: ThemePreset {
        ThemePreset(rawValue: presetRawValue) ?? .native
    }

    var body: some View {
        VStack(spacing: 0) {
            if panel.attachedToTopEdge {
                notchWingBand
                    .frame(height: panel.topEdgeInset)
            }

            header

            if panel.isDashboardOpen {
                pageSelector

                ScrollView {
                    Group {
                        switch page {
                        case .media: mediaPage
                        case .files: filesPage
                        case .clipboard: clipboardPage
                        case .weather: weatherPage
                        case .timer: timerPage
                        case .today: todayPage
                        case .notes: notesPage
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.visible)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            islandShape
                .fill(Color.black.opacity(opacity))
                .overlay {
                    islandShape
                        .fill(.ultraThinMaterial.opacity(glassIntensity * 0.18))
                }
                .overlay {
                    islandShape
                        .strokeBorder(
                            isDropTargeted
                                ? Color(hex: preset.accentHex)
                                : Color.white.opacity(0.10 + glassIntensity * 0.10),
                            lineWidth: isDropTargeted ? 2 : 1
                        )
                }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: timer.isRunning)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: panel.isDashboardOpen)
        .task(id: panel.isVisible) {
            guard panel.isVisible else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                timer.refresh()
            }
        }
        .onAppear {
            audio.refresh()
            batteryStatus = BatteryStatus.read()
            if panel.hasPendingDroppedFiles {
                page = .files
                panel.consumeDroppedFilesRequest()
            }
            if panel.isVisible && panel.isDashboardOpen && (page == .today || page == .weather) {
                network.start()
            }
        }
        .onChange(of: panel.isDashboardOpen) { _, isOpen in
            guard !isOpen else { return }
            clipboardText = nil
            camera.stop()
            panel.closeMirrorPreview()
            network.stop()
        }
        .onChange(of: panel.isDashboardOpen) { _, isOpen in
            if isOpen && panel.isVisible && (page == .today || page == .weather) {
                network.start()
            }
        }
        .onChange(of: location.isRequesting) { _, isRequesting in
            if isRequesting {
                panel.suspendHoverCollapse()
            } else {
                panel.resumeHoverCollapse()
            }
        }
        .onChange(of: music.isBusy) { _, isBusy in
            if isBusy {
                panel.suspendHoverCollapse()
            } else {
                panel.resumeHoverCollapse()
            }
        }
        .onChange(of: page) { _, newPage in
            if (newPage == .today || newPage == .weather) && panel.isDashboardOpen && panel.isVisible {
                network.start()
            } else {
                network.stop()
            }
        }
        .onChange(of: panel.isVisible) { _, isVisible in
            if !isVisible {
                clipboardText = nil
                camera.stop()
                panel.closeMirrorPreview()
                network.stop()
            } else if panel.isDashboardOpen && (page == .today || page == .weather) {
                network.start()
            }
        }
        .onDisappear {
            camera.stop()
            panel.closeMirrorPreview()
            network.stop()
        }
        .dropDestination(
            for: URL.self,
            action: { urls, _ in
                let fileURLs = urls.filter(\.isFileURL)
                shelf.add(urls: fileURLs)
                if !fileURLs.isEmpty {
                    page = .files
                    panel.consumeDroppedFilesRequest()
                }
                return !fileURLs.isEmpty
            },
            isTargeted: { isDropTargeted = $0 }
        )
        .accessibilityElement(children: .contain)
        .alert("Screenshot", isPresented: Binding(
            get: { screenshotAlertMessage != nil },
            set: { if !$0 { screenshotAlertMessage = nil } }
        )) {
            Button("OK") { screenshotAlertMessage = nil }
        } message: {
            Text(screenshotAlertMessage ?? "")
        }
    }

    // MARK: - Notch chrome

    private var islandShape: IslandSurfaceShape {
        if panel.attachedToTopEdge {
            let bottomRadius = panel.isDashboardOpen
                ? 24.0
                : min(max(cornerRadius, 12), max(12, panel.panelContentHeight * 0.42))
            return IslandSurfaceShape(
                attachedToTopEdge: true,
                topRadius: 0,
                bottomRadius: bottomRadius
            )
        }
        let radius = panel.isDashboardOpen ? 24.0 : cornerRadius
        return IslandSurfaceShape(
            attachedToTopEdge: false,
            topRadius: radius,
            bottomRadius: radius
        )
    }

    /// Controls that live on either side of the physical camera housing.
    @ViewBuilder
    private var notchWingBand: some View {
        if panel.usesWingChrome {
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(hex: preset.accentHex))
                        .accessibilityHidden(true)
                    if panel.wingWidth >= 82 {
                        Text("XNotch")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()

                Color.clear
                    .frame(width: panel.notchWidth)

                HStack(spacing: 2) {
                    headerIconButton(
                        title: panel.isDashboardOpen ? "Collapse controls" : "Open controls",
                        symbol: panel.isDashboardOpen ? "chevron.up" : "chevron.down"
                    ) {
                        panel.toggleDashboard()
                    }
                    closeButton
                }
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        } else {
            Color.clear
                .frame(maxWidth: .infinity)
        }
    }

    private var headerHeight: CGFloat {
        if panel.isDashboardOpen {
            return panel.attachedToTopEdge ? 48 : 52
        }
        return max(44, panel.panelContentHeight - panel.topEdgeInset)
    }

    private var usesCondensedHeader: Bool {
        panel.panelContentWidth < 335
    }

    private var header: some View {
        HStack(spacing: panel.usesWingChrome ? 5 : 4) {
            if !panel.usesWingChrome {
                Image(systemName: "sparkle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color(hex: preset.accentHex))
                    .frame(width: 24)
                    .accessibilityLabel("XNotch")
                Spacer(minLength: 4)
            }

            headerIconButton(
                title: camera.isActive ? "Show Mirror" : "Mirror",
                symbol: camera.isActive ? "video.fill" : "video",
                isActive: camera.isActive,
                disabled: camera.isStarting
            ) {
                openMirror()
            }

            screenshotHeaderButton

            if panel.usesWingChrome {
                Spacer(minLength: 4)
            }

            musicHeaderControls

            if !panel.usesWingChrome {
                headerIconButton(
                    title: panel.isDashboardOpen ? "Collapse controls" : "Open controls",
                    symbol: panel.isDashboardOpen ? "chevron.up" : "chevron.down"
                ) {
                    panel.toggleDashboard()
                }
                closeButton
            }
        }
        .padding(.horizontal, panel.attachedToTopEdge ? 10 : 9)
        .frame(height: headerHeight, alignment: .center)
    }

    private var closeButton: some View {
        headerIconButton(title: "Hide floating island", symbol: "xmark") {
            clipboardText = nil
            onHide()
        }
    }

    private var screenshotHeaderButton: some View {
        Button(action: captureScreenshot) {
            Group {
                if isCapturingScreenshot {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white)
                } else {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .frame(width: 26, height: 26)
            .foregroundStyle(.white.opacity(0.88))
            .background(Color.white.opacity(0.085), in: Circle())
            .contentShape(Circle())
            .opacity(isCapturingScreenshot ? 0.65 : 1)
        }
        .buttonStyle(IslandPressButtonStyle())
        .disabled(isCapturingScreenshot)
        .accessibilityLabel(isCapturingScreenshot ? "Capturing screenshot" : "Take Screenshot")
        .help(screenshotStatus ?? "Save to Desktop and add to Files and Screenshots shelves")
    }

    @ViewBuilder
    private var musicHeaderControls: some View {
        if music.isConnected {
            if !usesCondensedHeader, let track = music.nowPlaying {
                Text(track.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                    .frame(maxWidth: panel.isDashboardOpen ? 72 : 104, alignment: .trailing)
                    .help("\(track.title) · \(track.artist)")
            }
            if !usesCondensedHeader {
                headerIconButton(title: "Previous track", symbol: "backward.end.fill", disabled: music.isBusy) {
                    music.previousTrack()
                }
            }
            headerIconButton(
                title: music.nowPlaying?.isPlaying == true ? "Pause" : "Play",
                symbol: music.nowPlaying?.isPlaying == true ? "pause.fill" : "play.fill",
                disabled: music.isBusy
            ) {
                music.togglePlayback()
            }
            if !usesCondensedHeader {
                headerIconButton(title: "Next track", symbol: "forward.end.fill", disabled: music.isBusy) {
                    music.nextTrack()
                }
            }
        } else {
            Button {
                page = .media
                if !panel.isDashboardOpen {
                    panel.toggleDashboard()
                }
            } label: {
                Group {
                    if usesCondensedHeader {
                        Image(systemName: "music.note")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 26, height: 26)
                    } else {
                        Label("Media", systemImage: "music.note")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                    }
                }
                .foregroundStyle(Color.black.opacity(0.86))
                .background(Color(hex: preset.accentHex), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(IslandPressButtonStyle())
            .accessibilityLabel("Media controls")
            .help("Open Media controls")
        }
    }

    private func headerIconButton(
        title: String,
        symbol: String,
        isActive: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .foregroundStyle(isActive ? Color.black.opacity(0.86) : Color.white.opacity(0.88))
                .background(
                    isActive ? Color(hex: preset.accentHex) : Color.white.opacity(0.085),
                    in: Circle()
                )
                .contentShape(Circle())
                .opacity(disabled ? 0.5 : 1)
        }
        .buttonStyle(IslandPressButtonStyle())
        .disabled(disabled)
        .accessibilityLabel(title)
        .help(title)
    }

    private var pageSelector: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(IslandPage.allCases) { item in
                    Button {
                        page = item
                    } label: {
                        Label(item.title, systemImage: item.symbol)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(
                                page == item ? Color.white.opacity(0.16) : Color.white.opacity(0.055),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(page == item ? 1 : 0.72))
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollIndicators(.hidden)
        .padding(.bottom, 10)
    }

    private var mediaPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            musicPlayerCard

            Divider().overlay(.white.opacity(0.12))

            LabeledContent("Output volume", value: audio.isVolumeAvailable ? "\(Int(audio.volume * 100))%" : "Unavailable")
                .font(.caption)
            if audio.isVolumeAvailable {
                HStack(spacing: 10) {
                    Image(systemName: audio.volume == 0 ? "speaker.slash" : "speaker.wave.2")
                    Slider(
                        value: Binding(
                            get: { audio.volume },
                            set: { audio.setVolume($0) }
                        ),
                        in: 0...1
                    )
                    .accessibilityLabel("Output volume")
                    if let isMuted = audio.isMuted {
                        Button(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "speaker.wave.2" : "speaker.slash") {
                            audio.setMuted(!isMuted)
                        }
                        .labelStyle(.iconOnly)
                    }
                }
                .font(.caption)
            } else {
                Text(audio.status)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Divider().overlay(.white.opacity(0.12))

            HStack {
                Label(
                    batteryStatus.map { "\($0.percentage)% · \($0.isCharging ? "Charging" : $0.powerSource)" } ?? "Battery unavailable",
                    systemImage: batteryStatus?.isCharging == true ? "battery.100percent.bolt" : "battery.100percent"
                )
                .font(.caption)
                .lineLimit(1)
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") {
                    batteryStatus = BatteryStatus.read()
                    audio.refresh()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .help("Refresh system status")
            }

            Divider().overlay(.white.opacity(0.12))

        }
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private var musicPlayerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if music.availableSources.count > 1 {
                Picker(
                    "Player",
                    selection: Binding(
                        get: { music.source },
                        set: { music.selectSource($0) }
                    )
                ) {
                    ForEach(music.availableSources) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(music.isBusy)
                .accessibilityLabel("Media player")
            }

            HStack(spacing: 12) {
                Image(systemName: "music.note")
                    .font(.title2)
                    .foregroundStyle(Color(hex: preset.accentHex))
                    .frame(width: 48, height: 48)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 3) {
                    Text(music.nowPlaying?.title ?? "\(music.source.title) Player")
                        .font(.headline)
                        .lineLimit(1)
                    Text(music.nowPlaying.map { "\($0.artist) · \($0.album)" } ?? music.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(stacksMediaCardActions ? 3 : 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !stacksMediaCardActions {
                    musicConnectButton
                }
            }

            if stacksMediaCardActions {
                musicConnectButton
                    .frame(maxWidth: .infinity)
            }

            if let track = music.nowPlaying {
                ProgressView(value: track.duration > 0 ? min(track.position / track.duration, 1) : 0)
                    .tint(Color(hex: preset.accentHex))
                HStack {
                    Text(track.position.formattedMediaTime)
                    Spacer()
                    Text(track.duration.formattedMediaTime)
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

                HStack(spacing: 24) {
                    Spacer()
                    Button("Previous track", systemImage: "backward.end.fill") {
                        music.previousTrack()
                    }
                    .disabled(music.isBusy)
                    Button(track.isPlaying ? "Pause" : "Play", systemImage: track.isPlaying ? "pause.fill" : "play.fill") {
                        music.togglePlayback()
                    }
                    .font(.title3)
                    .disabled(music.isBusy)
                    Button("Next track", systemImage: "forward.end.fill") {
                        music.nextTrack()
                    }
                    .disabled(music.isBusy)
                    Spacer()
                }
                .buttonStyle(.plain)
                .labelStyle(.iconOnly)
            } else if music.isConnected {
                Text("No track selected. Playback updates automatically.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text(music.availableSources.count > 1
                     ? "XNotch detects a running player automatically. Connect if playback isn't detected; macOS may ask permission to send commands."
                     : "XNotch detects \(music.source.title) automatically. Connect if playback isn't detected; macOS may ask permission to send commands.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private var stacksMediaCardActions: Bool {
        panel.panelContentWidth < 340
    }

    @ViewBuilder
    private var musicConnectButton: some View {
        if !music.isConnected {
            Button("Connect", systemImage: "link") {
                music.connect()
            }
            .buttonStyle(.bordered)
            .disabled(music.isBusy)
        }
    }

    private var weatherPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Local weather")
                        .font(.headline)
                    Text(weather.cache?.weather.fetchedAt.formatted(date: .abbreviated, time: .shortened) ?? weather.status)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(weather.isLoading ? "Updating…" : "Refresh", systemImage: "arrow.clockwise") {
                    if !weatherEnabled {
                        weatherEnabled = true
                    }
                    Task { await weather.refresh() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(weather.isLoading || localOnly)
            }

            VStack(alignment: .leading, spacing: 6) {
                locationButton
                locationStatusText
            }

            Toggle("Auto-update every 20 minutes", isOn: $weather.autoRefreshEnabled)
                .font(.caption)
                .disabled(!weatherEnabled)
            Toggle("Local-only mode (blocks weather requests)", isOn: $localOnly)
                .font(.caption)
            if let error = weather.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }

            if let current = weather.cache?.weather {
                currentWeatherCard(current)
                weatherMetricGrid(current)
                forecastStrip(current.dailyForecast ?? [])
            } else {
                ContentUnavailableView(
                    localOnly ? "Weather is paused" : "No weather loaded",
                    systemImage: "cloud.sun",
                    description: Text(localOnly
                        ? "Turn off Local-only mode, enable weather, then Refresh or wait for the automatic update."
                        : "Enable weather and press Refresh, or wait for the next automatic update.")
                )
                .frame(maxWidth: .infinity, minHeight: 140)
            }

            Text("Weather updates automatically every 20 minutes while enabled and Local-only mode is off. Use Refresh anytime. AQI may be unavailable in some regions.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private var locationButton: some View {
        Button(location.isRequesting ? "Finding location…" : "Use approximate location", systemImage: "location") {
            location.requestApproximateLocation()
        }
        .buttonStyle(.bordered)
        .disabled(location.isRequesting)
    }

    private var locationStatusText: some View {
        Text(location.status)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(2)
    }

    @ViewBuilder
    private func currentWeatherCard(_ current: CurrentWeather) -> some View {
        if panel.panelContentWidth < 340 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    weatherConditionIcon(current.conditionCode)
                    weatherTemperature(current)
                    Spacer(minLength: 0)
                }
                weatherTemperatureDetails(current, alignment: .leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        } else {
            HStack(spacing: 14) {
                weatherConditionIcon(current.conditionCode)
                weatherTemperature(current)
                Spacer()
                weatherTemperatureDetails(current, alignment: .trailing)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func weatherConditionIcon(_ code: Int) -> some View {
        Image(systemName: weatherSymbol(for: code))
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: 42))
            .foregroundStyle(Color(hex: preset.accentHex))
            .frame(width: 62, height: 62)
    }

    private func weatherTemperature(_ current: CurrentWeather) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(current.temperatureCelsius, specifier: "%.0f")°")
                .font(.system(size: 42, weight: .medium, design: .rounded).monospacedDigit())
            Text(current.condition)
                .font(.callout.weight(.medium))
        }
    }

    @ViewBuilder
    private func weatherTemperatureDetails(
        _ current: CurrentWeather,
        alignment: HorizontalAlignment
    ) -> some View {
        if current.apparentTemperatureCelsius != nil
            || (current.dailyForecast?.first?.highCelsius != nil && current.dailyForecast?.first?.lowCelsius != nil) {
            VStack(alignment: alignment, spacing: 4) {
                if let apparent = current.apparentTemperatureCelsius {
                    Text("Feels like \(apparent, specifier: "%.0f")°")
                }
                if let high = current.dailyForecast?.first?.highCelsius,
                   let low = current.dailyForecast?.first?.lowCelsius {
                    Text("H:\(high, specifier: "%.0f")°  L:\(low, specifier: "%.0f")°")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func weatherMetricGrid(_ current: CurrentWeather) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 84), spacing: 9)],
            alignment: .leading,
            spacing: 9
        ) {
            weatherMetric("Wind", value: current.windSpeedKph.map { "\(Int($0.rounded())) km/h" } ?? "—", symbol: "wind")
            weatherMetric("Humidity", value: current.relativeHumidityPercent.map { "\($0)%" } ?? "—", symbol: "humidity")
            weatherMetric("Direction", value: current.windDirectionDegrees.map(compassDirection) ?? "—", symbol: "location.north")
            weatherMetric("Sunrise", value: current.dailyForecast?.first?.sunrise.map(sunTime) ?? "—", symbol: "sunrise")
            weatherMetric("Sunset", value: current.dailyForecast?.first?.sunset.map(sunTime) ?? "—", symbol: "sunset")
            weatherMetric("US AQI", value: current.usAirQualityIndex.map(String.init) ?? "—", symbol: "aqi.medium")
            weatherMetric("PM2.5", value: current.pm25MicrogramsPerCubicMeter.map { "\(Int($0.rounded())) µg/m³" } ?? "—", symbol: "aqi.low")
        }
    }

    private func weatherMetric(_ title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.callout.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(9)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }

    private func forecastStrip(_ days: [DailyWeatherForecast]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("5-day forecast")
                .font(.caption.weight(.semibold))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(days) { day in
                        VStack(spacing: 6) {
                            Text(forecastDay(day.date))
                                .font(.caption2.weight(.medium))
                            Image(systemName: weatherSymbol(for: day.conditionCode))
                                .foregroundStyle(Color(hex: preset.accentHex))
                            Text("\(day.highCelsius, specifier: "%.0f")° / \(day.lowCelsius, specifier: "%.0f")°")
                                .font(.caption2.monospacedDigit())
                            if let sunrise = day.sunrise, let sunset = day.sunset {
                                Text("\(sunTime(sunrise)) ↑")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                Text("\(sunTime(sunset)) ↓")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 82)
                        .padding(.vertical, 9)
                        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var timerPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(timer.isRunning ? timer.formattedRemaining : timer.hasFinished ? "Timer finished" : "Timer ready")
                        .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(timer.isRunning ? "Countdown running" : "Set a duration")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if timer.isRunning {
                    Button("Stop", systemImage: "stop.fill", role: .destructive) {
                        timer.cancel()
                    }
                }
            }

            if stacksTimerStartButton {
                VStack(spacing: 10) {
                    timerWheelRow
                    startTimerButton
                        .frame(maxWidth: .infinity)
                }
                .disabled(timer.isRunning)
            } else {
                HStack(alignment: .top, spacing: 2) {
                    timerWheelRow
                    Spacer(minLength: 4)
                    startTimerButton
                        .frame(height: 126)
                }
                .disabled(timer.isRunning)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 46), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach([1, 5, 10, 25, 60], id: \.self) { minutes in
                    Button(minutes == 60 ? "1 hr" : "\(minutes)m") {
                        timer.start(minutes: minutes)
                    }
                    .buttonStyle(.bordered)
                    .disabled(timer.isRunning)
                }
            }
        }
        .padding(14)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private var stacksTimerStartButton: Bool {
        panel.panelContentWidth < 400
    }

    private var timerWheelWidth: CGFloat {
        if panel.panelContentWidth < 320 { return 58 }
        if panel.panelContentWidth < 400 { return 66 }
        return 76
    }

    private var timerWheelRow: some View {
        HStack(spacing: 2) {
            DurationWheelPicker("hr", selection: $timerHours, range: 0...24, width: timerWheelWidth)
            Text(":").font(.title2.monospacedDigit())
            DurationWheelPicker("min", selection: $timerMinutes, range: 0...59, width: timerWheelWidth)
            Text(":").font(.title2.monospacedDigit())
            DurationWheelPicker("sec", selection: $timerSeconds, range: 0...59, width: timerWheelWidth)
        }
    }

    private var startTimerButton: some View {
        Button("Start") {
            timer.start(hours: timerHours, minutes: timerMinutes, seconds: timerSeconds)
        }
        .buttonStyle(.borderedProminent)
        .disabled(timer.isRunning || timerHours + timerMinutes + timerSeconds == 0)
    }

    private var clipboardPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(
                "Enable clipboard history",
                isOn: Binding(
                    get: { clipboardHistory.isEnabled },
                    set: { clipboardHistory.setEnabled($0) }
                )
            )
            .font(.caption.weight(.medium))

            Text("When enabled, XNotch checks for new plain-text copies once per second. Up to 10 items are saved locally across launches. Monitoring turns off when XNotch quits and must be enabled again.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Text(clipboardHistory.status)
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack {
                Button("Read clipboard now", systemImage: "eye") {
                    readClipboard()
                }
                .buttonStyle(.bordered)
                Spacer()
                if !clipboardHistory.entries.isEmpty {
                    Button("Clear all", systemImage: "trash", role: .destructive) {
                        clipboardHistory.clear()
                        clipboardText = nil
                    }
                    .buttonStyle(.bordered)
                }
            }

            if let clipboardText {
                Text(clipboardText)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                if clipboardWasTruncated {
                    Text("Current preview shortened to 2,000 characters.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Divider().overlay(.white.opacity(0.12))
            Text("Saved copies · \(clipboardHistory.entries.count)/\(ClipboardHistoryStore.maximumEntries)")
                .font(.caption.weight(.semibold))

            if clipboardHistory.entries.isEmpty {
                Text("No saved copies yet. Enable history, then copy text in any app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(clipboardHistory.entries) { entry in
                    HStack(alignment: .top, spacing: 8) {
                        Button {
                            clipboardHistory.copyToClipboard(entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.text)
                                    .font(.caption.monospaced())
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(entry.copiedAt.formatted(date: .abbreviated, time: .shortened)
                                     + (entry.wasTruncated ? " · shortened" : ""))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Copy this saved item back to the clipboard")

                        Button(role: .destructive) {
                            clipboardHistory.remove(entry)
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove saved clipboard item")
                    }
                    .padding(9)
                    .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
                }
            }
        }
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private var filesPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your local file shelf")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button("Add", systemImage: "plus") {
                    addFiles()
                }
                .buttonStyle(.bordered)
            }
            if shelf.files.isEmpty {
                Text("No files added. Add or drop files here; originals are not moved.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(shelf.files.prefix(8))) { file in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                            .resizable()
                            .frame(width: 24, height: 24)
                        Text(file.url.lastPathComponent)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Button("Reveal", systemImage: "folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([file.url])
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .help("Reveal in Finder")
                        ShareLink(item: file.url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .help("Share file")
                        Button(role: .destructive) {
                            shelf.remove(file)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .help("Remove from shelf; keep original")
                    }
                    .draggable(file.url)
                }
            }
        }
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private var todayPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.date.formatted(date: .complete, time: .shortened))
                        .font(.callout.weight(.semibold).monospacedDigit())
                    Text(network.isConnected == true ? "Network connected" : network.isConnected == false ? "Offline" : "Checking network…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Upcoming events").font(.caption.weight(.semibold))
                    Spacer()
                    if eventKit.calendarHasFullAccess {
                        Button("Refresh") { eventKit.refreshEvents() }
                            .buttonStyle(.borderless)
                    } else {
                        Button("Enable") { eventKit.requestCalendarAccess() }
                            .buttonStyle(.borderless)
                    }
                }
                if eventKit.calendarHasFullAccess {
                    if eventKit.events.isEmpty {
                        Text(eventKit.calendarStatus)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(eventKit.events.prefix(3)) { event in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title).font(.caption.weight(.medium)).lineLimit(1)
                                Text(event.start.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    Text("Calendar is read only after you grant access.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Reminders").font(.caption.weight(.semibold))
                    Spacer()
                    if eventKit.remindersHaveFullAccess {
                        Button("Refresh") { eventKit.refreshReminders() }
                            .buttonStyle(.borderless)
                    } else {
                        Button("Enable") { eventKit.requestRemindersAccess() }
                            .buttonStyle(.borderless)
                    }
                }
                if eventKit.remindersHaveFullAccess {
                    if eventKit.reminders.isEmpty {
                        Text(eventKit.reminderStatus)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(eventKit.reminders.prefix(3)) { reminder in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(reminder.title).font(.caption.weight(.medium)).lineLimit(1)
                                Text(reminder.dueDate?.formatted(date: .abbreviated, time: .shortened) ?? "No due date")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    Text("Reminders are read only after you grant access.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var notesPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Scratchpad", systemImage: "note.text")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(noteText.count) / \(notesCharacterLimit)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(noteText.count >= notesCharacterLimit ? Color.orange : Color.secondary)
            }

            ZStack(alignment: .topLeading) {
                if noteText.isEmpty {
                    Text("Type a thought… it saves on this Mac as you type.")
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.38))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 13)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $noteText)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.92))
                    .scrollContentBackground(.hidden)
                    .frame(height: 154)
                    .padding(4)
            }
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            }
            .onChange(of: noteText) { _, value in
                if value.count > notesCharacterLimit {
                    noteText = String(value.prefix(notesCharacterLimit))
                }
                noteCopyStatus = nil
            }

            HStack(spacing: 8) {
                Button("Copy", systemImage: "doc.on.doc") {
                    copyNote()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: preset.accentHex))
                .disabled(noteText.isEmpty)

                Spacer()

                Button("Clear", systemImage: "trash", role: .destructive) {
                    noteText = ""
                    noteCopyStatus = nil
                }
                .buttonStyle(.bordered)
                .disabled(noteText.isEmpty)
            }

            Text(noteCopyStatus ?? "Saved locally in app preferences. Nothing leaves this Mac.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private func copyNote() {
        guard !noteText.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(noteText, forType: .string)
        noteCopyStatus = "Copied note to the clipboard."
    }

    private func readClipboard() {
        guard let value = NSPasteboard.general.string(forType: .string), !value.isEmpty else {
            clipboardText = "No plain-text clipboard content."
            clipboardWasTruncated = false
            return
        }
        clipboardWasTruncated = value.count > 2_000
        clipboardText = String(value.prefix(2_000))
    }

    private func captureScreenshot() {
        guard !isCapturingScreenshot else { return }
        isCapturingScreenshot = true
        screenshotAlertMessage = nil
        screenshotStatus = "Capturing the main display…"
        panel.suspendHoverCollapse()
        Task { @MainActor in
            defer {
                isCapturingScreenshot = false
                panel.resumeHoverCollapse()
            }
            var savedURL: URL?
            do {
                let url = try await ScreenshotCaptureService.captureMainDisplayToDesktop()
                savedURL = url
                try await screenshotLibrary.importCapture(url)
                shelf.add(urls: [url])
                screenshotStatus = "Saved to Desktop and added to your Files and Screenshots shelves."
            } catch {
                let message = if savedURL == nil {
                    error.localizedDescription
                } else {
                    "Saved to Desktop, but could not add it to the shelf: \(error.localizedDescription)"
                }
                screenshotStatus = message
                screenshotAlertMessage = message
            }
        }
    }

    private func openMirror() {
        if !camera.isActive && !camera.isStarting {
            camera.start()
        }
        panel.openMirrorPreview(camera: camera)
    }

    private func addFiles() {
        let openPanel = NSOpenPanel()
        openPanel.title = "Add files to the XNotch shelf"
        openPanel.prompt = "Add to Shelf"
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = true
        openPanel.allowedContentTypes = [.item]
        panel.suspendHoverCollapse()
        defer { panel.resumeHoverCollapse() }
        guard openPanel.runModal() == .OK else { return }
        shelf.add(urls: openPanel.urls)
    }

    private func weatherSymbol(for code: Int) -> String {
        switch code {
        case 0, 1: "sun.max.fill"
        case 2, 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...67, 80...82: "cloud.drizzle.fill"
        case 71...77, 85...86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud"
        }
    }

    private func forecastDay(_ value: String) -> String {
        let parts = value.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), let day = Int(parts[2]) else {
            return value
        }
        var components = DateComponents()
        components.month = month
        components.day = day
        guard let date = Calendar.current.date(from: components) else { return value }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }

    private func sunTime(_ value: String) -> String {
        guard let separator = value.firstIndex(of: "T") else { return value }
        let time = value[value.index(after: separator)...]
        return String(time.prefix(5))
    }

    private func compassDirection(_ degrees: Double) -> String {
        let directions = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int((degrees / 45).rounded()) % directions.count
        return directions[index]
    }

}

private struct IslandSurfaceShape: InsettableShape {
    let attachedToTopEdge: Bool
    let topRadius: CGFloat
    let bottomRadius: CGFloat
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard insetRect.width > 0, insetRect.height > 0 else { return Path() }
        if attachedToTopEdge {
            return UnevenRoundedRectangle(
                topLeadingRadius: max(0, topRadius - insetAmount),
                bottomLeadingRadius: max(0, bottomRadius - insetAmount),
                bottomTrailingRadius: max(0, bottomRadius - insetAmount),
                topTrailingRadius: max(0, topRadius - insetAmount),
                style: .continuous
            )
            .path(in: insetRect)
        }
        return RoundedRectangle(
            cornerRadius: max(0, bottomRadius - insetAmount),
            style: .continuous
        )
        .path(in: insetRect)
    }

    func inset(by amount: CGFloat) -> IslandSurfaceShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

private struct IslandPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

private extension Double {
    var formattedMediaTime: String {
        let totalSeconds = max(Int(self), 0)
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}

@MainActor
private final class ApproximateWeatherLocation: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published private(set) var status = "Location is not used unless you ask."
    @Published private(set) var isRequesting = false

    private let manager = CLLocationManager()
    private var waitingForAuthorization = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func requestApproximateLocation() {
        switch manager.authorizationStatus {
        case .authorizedAlways:
            requestOneLocation()
        case .notDetermined:
            isRequesting = true
            waitingForAuthorization = true
            status = "Waiting for Location permission…"
            manager.requestWhenInUseAuthorization()
        case .denied:
            status = "Location access is denied. Check System Settings → Privacy & Security → Location Services."
        case .restricted:
            status = "Location access is restricted by macOS."
        @unknown default:
            status = "Location authorization is unavailable."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard waitingForAuthorization else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways:
            waitingForAuthorization = false
            requestOneLocation()
        case .denied, .restricted:
            waitingForAuthorization = false
            isRequesting = false
            status = "Location access was not granted."
        case .notDetermined:
            break
        @unknown default:
            waitingForAuthorization = false
            isRequesting = false
            status = "Location authorization is unavailable."
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else {
            isRequesting = false
            status = "No location result was provided."
            return
        }
        let latitude = (location.coordinate.latitude * 100).rounded() / 100
        let longitude = (location.coordinate.longitude * 100).rounded() / 100
        UserDefaults.standard.set(String(format: "%.2f", latitude), forKey: "weather.latitude")
        UserDefaults.standard.set(String(format: "%.2f", longitude), forKey: "weather.longitude")
        isRequesting = false
        status = "Approximate coordinates saved locally. Press Refresh or let automatic updates run."
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        isRequesting = false
        status = "Location lookup failed: \(error.localizedDescription)"
    }

    private func requestOneLocation() {
        isRequesting = true
        status = "Requesting one approximate location…"
        manager.requestLocation()
    }
}

@MainActor
private final class IslandNetworkStatus: ObservableObject {
    @Published private(set) var isConnected: Bool?
    private var monitor: NWPathMonitor?
    private let queue = DispatchQueue(label: "dev.xnotch.island-network-status")

    func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                self?.isConnected = path.status == .satisfied
            }
        }
        monitor.start(queue: queue)
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
        isConnected = nil
    }

    deinit {
        monitor?.cancel()
    }
}
