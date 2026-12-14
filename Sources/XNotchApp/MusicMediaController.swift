import AppKit
import Combine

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
    @Published private(set) var status = "Connect to Music for playback controls."

    private let queue = DispatchQueue(label: "dev.xnotch.music-automation", qos: .userInitiated)

    func connect() {
        guard isMusicRunning else {
            status = "Open Music, start or select a track, then connect."
            return
        }
        run(script: MusicAppleEvents.nowPlayingScript, isRefresh: true)
    }

    func refresh() {
        guard isConnected else { return }
        guard isMusicRunning else {
            isConnected = false
            nowPlaying = nil
            status = "Music is not running. Open it and reconnect."
            return
        }
        run(script: MusicAppleEvents.nowPlayingScript, isRefresh: true)
    }

    func togglePlayback() {
        perform(MusicAppleEvents.playPauseScript)
    }

    func previousTrack() {
        perform(MusicAppleEvents.previousTrackScript)
    }

    func nextTrack() {
        perform(MusicAppleEvents.nextTrackScript)
    }

    private var isMusicRunning: Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.Music" && !$0.isTerminated
        }
    }

    private func perform(_ script: String) {
        guard isConnected else {
            status = "Connect to Music before using playback controls."
            return
        }
        guard isMusicRunning else {
            isConnected = false
            nowPlaying = nil
            status = "Music is not running. Open it and reconnect."
            return
        }
        run(script: script, isRefresh: false)
    }

    private func run(script: String, isRefresh: Bool) {
        guard !isBusy else { return }
        isBusy = true
        status = isRefresh ? "Connecting to Music…" : "Sending playback command…"
        queue.async { [weak self] in
            let result = MusicAppleEvents.execute(script)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBusy = false
                switch result {
                case .success(let output):
                    if isRefresh {
                        self.isConnected = true
                        self.nowPlaying = MusicTrack.parse(output)
                        self.status = self.nowPlaying.map { $0.isPlaying ? "Now playing" : "Paused" }
                            ?? "Music is open, but no track is selected."
                    } else {
                        self.status = "Playback updated"
                        self.refresh()
                    }
                case .failure(let message):
                    self.isConnected = false
                    self.nowPlaying = nil
                    self.status = "Music access failed: \(message)"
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

    static let nowPlayingScript = """
    tell application id "com.apple.Music"
        set playbackState to (player state as text)
        if playbackState is "stopped" then return "stopped"
        try
            set trackName to name of current track
            set trackArtist to artist of current track
            set trackAlbum to album of current track
            set trackPosition to player position
            set trackDuration to duration of current track
            return playbackState & tab & trackName & tab & trackArtist & tab & trackAlbum & tab & (trackPosition as text) & tab & (trackDuration as text)
        on error
            return playbackState
        end try
    end tell
    """

    static let playPauseScript = """
    tell application id "com.apple.Music" to playpause
    """
    static let previousTrackScript = """
    tell application id "com.apple.Music" to previous track
    """
    static let nextTrackScript = """
    tell application id "com.apple.Music" to next track
    """

    static func execute(_ source: String) -> Result {
        guard let script = NSAppleScript(source: source) else {
            return .failure("The Music automation command could not be prepared.")
        }
        var error: NSDictionary?
        let output = script.executeAndReturnError(&error)
        if let message = error?["NSAppleScriptErrorMessage"] as? String {
            return .failure(message)
        }
        return .success(output.stringValue ?? "")
    }
}

private extension MusicTrack {
    static func parse(_ output: String) -> MusicTrack? {
        let fields = output.components(separatedBy: "\t")
        guard fields.count >= 6,
              let position = Double(fields[4]),
              let duration = Double(fields[5]),
              position.isFinite, duration.isFinite else {
            return nil
        }
        return MusicTrack(
            title: fields[1],
            artist: fields[2],
            album: fields[3],
            isPlaying: fields[0] == "playing",
            position: max(position, 0),
            duration: max(duration, 0)
        )
    }
}
