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

    var id: String { rawValue }

    var title: String {
        switch self {
        case .media: "Media"
        case .files: "Files"
        case .clipboard: "Clipboard"
        case .weather: "Weather"
        case .timer: "Timer"
        case .today: "Today"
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
    @StateObject private var music = MusicMediaController()
    @StateObject private var network = IslandNetworkStatus()
    @StateObject private var weather = IslandWeatherStatus()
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

    private var preset: ThemePreset {
        ThemePreset(rawValue: presetRawValue) ?? .native
    }

    var body: some View {
        VStack(spacing: 0) {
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
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.visible)
            }
        }
        .padding(panel.isDashboardOpen ? 12 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: panel.isDashboardOpen ? 24 : cornerRadius)
                .fill(Color.black.opacity(opacity))
                .overlay {
                    RoundedRectangle(cornerRadius: panel.isDashboardOpen ? 24 : cornerRadius)
                        .fill(.ultraThinMaterial.opacity(glassIntensity * 0.18))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: panel.isDashboardOpen ? 24 : cornerRadius)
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
        .task(id: page == .media && panel.isDashboardOpen && panel.isVisible && music.isConnected) {
            guard page == .media, panel.isDashboardOpen, panel.isVisible, music.isConnected else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(4))
                } catch {
                    return
                }
                music.refresh()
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

    private var header: some View {
        HStack(spacing: panel.isDashboardOpen ? 4 : 6) {
            Image(systemName: "sparkle")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(hex: preset.accentHex))
                .frame(width: 26)
                .accessibilityLabel("XNotch")

            Spacer(minLength: 12)

            Button {
                openMirror()
            } label: {
                Image(systemName: camera.isActive ? "video.fill" : "video")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(Color(hex: preset.accentHex))
            .accessibilityLabel(camera.isActive ? "Show Mirror" : "Mirror")
            .help(camera.isActive ? "Show Mirror preview" : "Open Mirror preview")
            .disabled(camera.isStarting)

            Button(action: captureScreenshot) {
                if isCapturingScreenshot {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 16, height: 16)
                } else if music.isConnected || panel.isDashboardOpen {
                    Image(systemName: "camera.viewfinder")
                        .frame(width: 16, height: 16)
                } else {
                    Label("Screenshot", systemImage: "camera.viewfinder")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isCapturingScreenshot)
            .accessibilityLabel(isCapturingScreenshot ? "Capturing screenshot" : "Take Screenshot")
            .help(screenshotStatus ?? "Save to Desktop and add to Files and Screenshots shelves")

            if music.isConnected {
                if let track = music.nowPlaying {
                    Text(track.title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .frame(maxWidth: panel.isDashboardOpen ? 64 : 120, alignment: .trailing)
                        .help("\(track.title) · \(track.artist)")
                } else {
                    Text("Music")
                        .font(.caption.weight(.medium))
                }
                Button("Previous track", systemImage: "backward.end.fill") {
                    music.previousTrack()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .disabled(music.isBusy)
                Button(music.nowPlaying?.isPlaying == true ? "Pause" : "Play", systemImage: music.nowPlaying?.isPlaying == true ? "pause.fill" : "play.fill") {
                    music.togglePlayback()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .disabled(music.isBusy)
                Button("Next track", systemImage: "forward.end.fill") {
                    music.nextTrack()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .disabled(music.isBusy)
            } else {
                Button {
                    page = .media
                    if !panel.isDashboardOpen {
                        panel.toggleDashboard()
                    }
                } label: {
                    if panel.isDashboardOpen {
                        Image(systemName: "music.note")
                            .frame(width: 16, height: 16)
                    } else {
                        Label("Music", systemImage: "music.note")
                            .font(.caption.weight(.medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(Color(hex: preset.accentHex))
                .accessibilityLabel("Music")
                .help("Open Music controls")
            }

            Button(action: panel.toggleDashboard) {
                Image(systemName: panel.isDashboardOpen ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.bold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.75))
            .help(panel.isDashboardOpen ? "Close controls" : "Open controls")
            .accessibilityLabel(panel.isDashboardOpen ? "Close notch controls" : "Open notch controls")

            Button {
                clipboardText = nil
                onHide()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.65))
            .help("Hide floating island")
            .accessibilityLabel("Hide floating island")
        }
        .padding(.horizontal, 9)
        .frame(height: max(42, panel.surfaceHeight - 16), alignment: .center)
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
            HStack(spacing: 12) {
                Image(systemName: "music.note")
                    .font(.title2)
                    .foregroundStyle(Color(hex: preset.accentHex))
                    .frame(width: 48, height: 48)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 3) {
                    Text(music.nowPlaying?.title ?? "Music Player")
                        .font(.headline)
                        .lineLimit(1)
                    Text(music.nowPlaying.map { "\($0.artist) · \($0.album)" } ?? music.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button(music.isConnected ? "Refresh" : "Connect", systemImage: music.isConnected ? "arrow.clockwise" : "link") {
                    music.isConnected ? music.refresh() : music.connect()
                }
                .buttonStyle(.bordered)
                .disabled(music.isBusy)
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
            } else {
                Text("Connect only to the Music app. macOS may ask permission to send Music playback commands.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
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

            HStack(spacing: 10) {
                Button(location.isRequesting ? "Finding location…" : "Use approximate location", systemImage: "location") {
                    location.requestApproximateLocation()
                }
                .buttonStyle(.bordered)
                .disabled(location.isRequesting)
                Text(location.status)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Toggle("Local-only mode (blocks weather requests)", isOn: $localOnly)
                .font(.caption)
            if let error = weather.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }

            if let current = weather.cache?.weather {
                HStack(spacing: 14) {
                    Image(systemName: weatherSymbol(for: current.conditionCode))
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 42))
                        .foregroundStyle(Color(hex: preset.accentHex))
                        .frame(width: 62, height: 62)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(current.temperatureCelsius, specifier: "%.0f")°")
                            .font(.system(size: 42, weight: .medium, design: .rounded).monospacedDigit())
                        Text(current.condition)
                            .font(.callout.weight(.medium))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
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
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))

                weatherMetricGrid(current)
                forecastStrip(current.dailyForecast ?? [])
            } else {
                ContentUnavailableView(
                    localOnly ? "Weather is paused" : "No weather loaded",
                    systemImage: "cloud.sun",
                    description: Text(localOnly
                        ? "Turn off Local-only mode, then refresh to fetch weather."
                        : "Enable weather and press Refresh. Requests are made only when you ask.")
                )
                .frame(maxWidth: .infinity, minHeight: 140)
            }

            Text("Weather and air-quality data are requested from Open-Meteo only after Refresh. AQI may be unavailable in some regions.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private func weatherMetricGrid(_ current: CurrentWeather) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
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

            HStack(spacing: 2) {
                DurationWheelPicker("hr", selection: $timerHours, range: 0...24)
                Text(":").font(.title2.monospacedDigit())
                DurationWheelPicker("min", selection: $timerMinutes, range: 0...59)
                Text(":").font(.title2.monospacedDigit())
                DurationWheelPicker("sec", selection: $timerSeconds, range: 0...59)
                Spacer(minLength: 4)
                Button("Start") {
                    timer.start(hours: timerHours, minutes: timerMinutes, seconds: timerSeconds)
                }
                .buttonStyle(.borderedProminent)
                .disabled(timer.isRunning || timerHours + timerMinutes + timerSeconds == 0)
            }
            .disabled(timer.isRunning)

            HStack(spacing: 8) {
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
        Task { @MainActor in
            defer { isCapturingScreenshot = false }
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
        let panel = NSOpenPanel()
        panel.title = "Add files to the XNotch shelf"
        panel.prompt = "Add to Shelf"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.item]
        guard panel.runModal() == .OK else { return }
        shelf.add(urls: panel.urls)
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
        status = "Approximate coordinates saved locally. Press Refresh to request weather."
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
private final class IslandWeatherStatus: ObservableObject {
    @Published private(set) var cache: WeatherCache?
    @Published var status = "Weather is off"
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: "weather.cache") {
            do {
                cache = try JSONDecoder().decode(WeatherCache.self, from: data)
                status = "Cached weather"
            } catch {
                status = "Saved weather cache is unreadable"
                errorMessage = error.localizedDescription
            }
        }
    }

    func refresh() async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "weather.enabled") else {
            status = "Enable weather first."
            return
        }
        guard defaults.object(forKey: "privacy.localOnly") != nil,
              !defaults.bool(forKey: "privacy.localOnly") else {
            status = "Local-only mode blocks weather."
            return
        }
        guard let latitude = Double(defaults.string(forKey: "weather.latitude") ?? ""),
              let longitude = Double(defaults.string(forKey: "weather.longitude") ?? "") else {
            status = "Enter coordinates in Weather settings."
            return
        }

        let coordinates: WeatherCoordinates
        do {
            coordinates = try WeatherCoordinates(latitude: latitude, longitude: longitude)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        isLoading = true
        errorMessage = nil
        status = "Requesting Open-Meteo…"
        defaults.set(Date.now.timeIntervalSince1970, forKey: "privacy.weather.lastRequest")
        defaults.set(status, forKey: "privacy.weather.status")
        defer { isLoading = false }

        do {
            let client: any WeatherClient = OpenMeteoWeatherClient()
            let weather = try await client.currentWeather(at: coordinates)
            let cache = WeatherCache(weather: weather)
            let data = try JSONEncoder().encode(cache)
            defaults.set(data, forKey: "weather.cache")
            self.cache = cache
            status = "Updated from Open-Meteo"
            defaults.set(status, forKey: "privacy.weather.status")
        } catch {
            status = "Weather request failed"
            errorMessage = error.localizedDescription
            defaults.set(status, forKey: "privacy.weather.status")
        }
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
