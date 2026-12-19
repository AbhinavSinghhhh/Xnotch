import AppKit
import Combine

enum MediaSource: String, CaseIterable, Identifiable, Sendable {
    case music
    case spotify

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: "Music"
        case .spotify: "Spotify"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }

    @MainActor
    var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) != nil
    }
}

struct MusicTrack: Equatable, Sendable {
    let title: String
    let artist: String
    let album: String
    let isPlaying: Bool
    let position: Double
    let duration: Double
}

@MainActor
final class MusicMediaController: ObservableObject {
    @Published private(set) var nowPlaying: MusicTrack?
    @Published private(set) var isConnected = false
    @Published private(set) var isBusy = false
    @Published private(set) var source: MediaSource
    @Published private(set) var status: String

    var availableSources: [MediaSource] {
        MediaSource.allCases.filter { $0.isInstalled || $0 == source }
    }

    private let queue = DispatchQueue(label: "dev.xnotch.media-automation", qos: .userInitiated)
    private let defaults: UserDefaults
    private let sourceKey = "media.source"
    private let pollInterval: Duration = .seconds(5)
    private var generation = 0
    private var pollTask: Task<Void, Never>?
    private var isScriptInFlight = false
    private var lastRunningState: Bool?
    /// A player the user picked explicitly is not replaced by auto-detection
    /// until it connects or stops, so choosing an installed but stopped player
    /// leaves time to press Connect before it is launched.
    private var hasManualSourceSelection = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedSource = defaults.string(forKey: sourceKey)
            .flatMap(MediaSource.init(rawValue:))
        let installedSource = MediaSource.allCases.first(where: \.isInstalled)
        let savedInstalledSource = savedSource.flatMap { $0.isInstalled ? $0 : nil }
        let runningSources = MediaSource.allCases.filter { candidate in
            candidate.isInstalled && NSWorkspace.shared.runningApplications.contains {
                $0.bundleIdentifier == candidate.bundleIdentifier && !$0.isTerminated
            }
        }
        source = savedInstalledSource.flatMap { runningSources.contains($0) ? $0 : nil }
            ?? runningSources.first
            ?? savedInstalledSource
            ?? installedSource
            ?? savedSource
            ?? .music
        status = "Looking for a running player…"

        refreshIdleStatus(force: true)
        startPolling()
        if isRunning(source), isAuthorized(source) {
            run(script: MusicAppleEvents.nowPlayingScript(for: source), isRefresh: true, automatic: true)
        }
    }

    deinit {
        pollTask?.cancel()
    }

    func selectSource(_ newSource: MediaSource) {
        guard newSource != source, !isBusy else { return }
        generation += 1
        hasManualSourceSelection = true
        source = newSource
        defaults.set(newSource.rawValue, forKey: sourceKey)
        isConnected = false
        nowPlaying = nil
        lastRunningState = nil
        refreshIdleStatus(force: true)

        if isRunning(newSource), isAuthorized(newSource) {
            run(script: MusicAppleEvents.nowPlayingScript(for: newSource), isRefresh: true, automatic: true)
        }
    }

    func connect() {
        guard !isBusy, !isScriptInFlight else { return }
        guard source.isInstalled else {
            status = "\(source.title) is not installed on this Mac."
            return
        }
        if isRunning(source) {
            run(script: MusicAppleEvents.nowPlayingScript(for: source), isRefresh: true)
        } else {
            launch(source)
        }
    }

    func refresh() {
        guard isConnected, !isBusy, !isScriptInFlight else { return }
        guard isRunning(source) else {
            isConnected = false
            nowPlaying = nil
            lastRunningState = false
            hasManualSourceSelection = false
            status = "\(source.title) is not running."
            return
        }
        run(script: MusicAppleEvents.nowPlayingScript(for: source), isRefresh: true)
    }

    func togglePlayback() {
        perform(MusicAppleEvents.playPauseScript(for: source))
    }

    func previousTrack() {
        perform(MusicAppleEvents.previousTrackScript(for: source))
    }

    func nextTrack() {
        perform(MusicAppleEvents.nextTrackScript(for: source))
    }

    private func isRunning(_ source: MediaSource) -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == source.bundleIdentifier && !$0.isTerminated
        }
    }

    private func isAuthorized(_ source: MediaSource) -> Bool {
        defaults.bool(forKey: authorizationKey(for: source))
    }

    private func authorizationKey(for source: MediaSource) -> String {
        "media.authorized.\(source.rawValue)"
    }

    private func perform(_ script: String) {
        guard isConnected else {
            status = "Connect before using playback controls."
            return
        }
        guard isRunning(source) else {
            isConnected = false
            nowPlaying = nil
            lastRunningState = false
            hasManualSourceSelection = false
            status = "\(source.title) is not running."
            return
        }
        run(script: script, isRefresh: false)
    }

    private func launch(_ source: MediaSource) {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleIdentifier) else {
            status = "\(source.title) is not installed on this Mac."
            return
        }
        generation += 1
        let launchGeneration = generation
        isBusy = true
        status = "Opening \(source.title)…"

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { [weak self] _, error in
            Task { @MainActor [weak self] in
                guard let self, self.generation == launchGeneration else { return }
                if let error {
                    self.isBusy = false
                    self.status = "Could not open \(source.title): \(error.localizedDescription)"
                    return
                }
                do {
                    try await Task.sleep(for: .seconds(1.2))
                } catch {
                    return
                }
                guard self.generation == launchGeneration else { return }
                self.isBusy = false
                self.lastRunningState = true
                self.run(script: MusicAppleEvents.nowPlayingScript(for: source), isRefresh: true)
            }
        }
    }

    private func startPolling() {
        guard pollTask == nil else { return }
        let interval = pollInterval
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: interval)
                } catch {
                    return
                }
                guard let self else { return }
                self.poll()
            }
        }
    }

    private func poll() {
        guard !isBusy, !isScriptInFlight else { return }

        if isConnected {
            guard isRunning(source) else {
                isConnected = false
                nowPlaying = nil
                lastRunningState = false
                hasManualSourceSelection = false
                refreshIdleStatus(force: true)
                return
            }
            run(script: MusicAppleEvents.nowPlayingScript(for: source), isRefresh: true, automatic: true)
            return
        }

        if !hasManualSourceSelection,
           !isRunning(source),
           let running = MediaSource.allCases.first(where: { isRunning($0) }),
           running != source {
            source = running
            defaults.set(running.rawValue, forKey: sourceKey)
            generation += 1
            lastRunningState = nil
        }

        refreshIdleStatus()
        if isRunning(source), isAuthorized(source) {
            run(script: MusicAppleEvents.nowPlayingScript(for: source), isRefresh: true, automatic: true)
        }
    }

    private func refreshIdleStatus(force: Bool = false) {
        let running = isRunning(source)
        if !force, lastRunningState == running { return }
        lastRunningState = running

        if !source.isInstalled {
            status = "\(source.title) is not installed on this Mac."
        } else if running {
            status = isAuthorized(source)
                ? "Checking \(source.title)…"
                : "\(source.title) is running. Connect to show playback."
        } else {
            status = "Open \(source.title), then Connect."
        }
    }

    private func run(script: String, isRefresh: Bool, automatic: Bool = false) {
        guard !isScriptInFlight, !isBusy else { return }
        let commandSource = source
        let commandGeneration = generation
        isScriptInFlight = true
        if !automatic {
            isBusy = true
            status = isRefresh ? "Connecting to \(commandSource.title)…" : "Sending playback command…"
        }
        queue.async { [weak self] in
            let result = MusicAppleEvents.execute(script)
            DispatchQueue.main.async {
                guard let self,
                      self.generation == commandGeneration,
                      self.source == commandSource else {
                    self?.isScriptInFlight = false
                    return
                }
                self.isScriptInFlight = false
                if !automatic {
                    self.isBusy = false
                }
                switch result {
                case .success(let output):
                    if isRefresh {
                        self.isConnected = true
                        self.nowPlaying = MusicTrack.parse(output, source: commandSource)
                        self.defaults.set(true, forKey: self.authorizationKey(for: commandSource))
                        self.status = self.nowPlaying.map { $0.isPlaying ? "Now playing" : "Paused" }
                            ?? "No track selected."
                    } else {
                        self.status = "Playback updated"
                        self.refresh()
                    }
                case .failure(let message):
                    self.isConnected = false
                    self.nowPlaying = nil
                    self.defaults.set(false, forKey: self.authorizationKey(for: commandSource))
                    self.status = "\(commandSource.title) access failed: \(message)"
                }
            }
        }
    }
}

private enum MusicAppleEvents {
    enum Result {
        case success(String)
        case failure(String)
    }

    static func nowPlayingScript(for source: MediaSource) -> String {
        let durationExpression = source == .spotify
            ? "(duration of current track) / 1000"
            : "duration of current track"
        return """
        tell application \(applicationReference(for: source))
            set playbackState to (player state as text)
            if playbackState is "stopped" then return "stopped"
            try
                set trackName to name of current track
                set trackArtist to artist of current track
                set trackAlbum to album of current track
                set trackPosition to player position
                set trackDuration to \(durationExpression)
                return playbackState & tab & trackName & tab & trackArtist & tab & trackAlbum & tab & (trackPosition as text) & tab & (trackDuration as text)
            on error
                return playbackState
            end try
        end tell
        """
    }

    static func playPauseScript(for source: MediaSource) -> String {
        "tell application \(applicationReference(for: source)) to playpause"
    }

    static func previousTrackScript(for source: MediaSource) -> String {
        "tell application \(applicationReference(for: source)) to previous track"
    }

    static func nextTrackScript(for source: MediaSource) -> String {
        "tell application \(applicationReference(for: source)) to next track"
    }

    private static func applicationReference(for source: MediaSource) -> String {
        "id \"\(source.bundleIdentifier)\""
    }

    static func execute(_ source: String) -> Result {
        guard let script = NSAppleScript(source: source) else {
            return .failure("The media automation command could not be prepared.")
        }
        var error: NSDictionary?
        let output = script.executeAndReturnError(&error)
        if let error {
            let message = error[NSAppleScript.errorMessage] as? String
                ?? error[NSAppleScript.errorBriefMessage] as? String
                ?? "The player did not accept the command."
            return .failure(message)
        }
        return .success(output.stringValue ?? "")
    }
}

private extension MusicTrack {
    static func parse(_ output: String, source: MediaSource) -> MusicTrack? {
        let fields = output.components(separatedBy: "\t")
        guard fields.count >= 6,
              let position = Double(fields[4]),
              let rawDuration = Double(fields[5]),
              position.isFinite, rawDuration.isFinite else {
            return nil
        }
        // Spotify's AppleScript returns track duration in milliseconds; the
        // generated script converts it to seconds before parsing.
        return MusicTrack(
            title: fields[1],
            artist: fields[2],
            album: fields[3],
            isPlaying: fields[0] == "playing",
            position: max(position, 0),
            duration: max(rawDuration, 0)
        )
    }
}
