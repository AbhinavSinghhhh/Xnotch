import AppKit
import Combine
import Foundation

struct ClipboardEntry: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let text: String
    let copiedAt: Date
    let wasTruncated: Bool

    init(text: String, copiedAt: Date = .now, limit: Int) {
        id = UUID().uuidString
        wasTruncated = text.count > limit
        self.text = String(text.prefix(limit))
        self.copiedAt = copiedAt
    }
}

@MainActor
final class ClipboardHistoryStore: NSObject, ObservableObject {
    static let maximumEntries = 10
    static let maximumCharactersPerEntry = 4_000

    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var isEnabled = false
    @Published private(set) var status = "Clipboard history is off"

    private let defaults: UserDefaults
    private let storageKey = "clipboard.history.entries"
    private var pollingTimer: Timer?
    private var lastChangeCount: Int?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        load()
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        pollingTimer?.invalidate()
        pollingTimer = nil
        isEnabled = enabled

        guard enabled else {
            lastChangeCount = nil
            status = "Clipboard history paused"
            return
        }

        lastChangeCount = NSPasteboard.general.changeCount
        status = "Watching for new plain-text copies"
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            Task { @MainActor in
                self.captureChangedClipboard()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollingTimer = timer
    }

    func copyToClipboard(_ entry: ClipboardEntry) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(entry.text, forType: .string)
        lastChangeCount = pasteboard.changeCount
        status = "Copied from local history"
    }

    func remove(_ entry: ClipboardEntry) {
        entries.removeAll { $0.id == entry.id }
        persist()
    }

    func clear() {
        entries.removeAll()
        defaults.removeObject(forKey: storageKey)
        status = isEnabled ? "History cleared; monitoring remains on" : "History cleared"
    }

    private func captureChangedClipboard() {
        guard isEnabled else { return }
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount

        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            status = "Ignored non-text clipboard item"
            return
        }

        let entry = ClipboardEntry(text: text, limit: Self.maximumCharactersPerEntry)
        guard !entries.contains(where: { $0.text == entry.text }) else {
            status = "Copy already saved"
            return
        }
        entries.insert(entry, at: 0)
        if entries.count > Self.maximumEntries {
            entries.removeLast(entries.count - Self.maximumEntries)
        }
        persist()
        status = entry.wasTruncated
            ? "Saved text preview (limited to \(Self.maximumCharactersPerEntry) characters)"
            : "Saved new clipboard text locally"
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey) else { return }
        guard data.count <= 256 * 1024 else {
            status = "Clipboard history storage is too large to load."
            return
        }
        do {
            let saved = try JSONDecoder().decode([ClipboardEntry].self, from: data)
            guard saved.count <= Self.maximumEntries,
                  saved.allSatisfy({ $0.text.count <= Self.maximumCharactersPerEntry }) else {
                status = "Clipboard history is invalid and was not loaded."
                return
            }
            entries = saved
            status = saved.isEmpty ? "No clipboard copies saved" : "Loaded \(saved.count) saved copies"
        } catch {
            status = "Clipboard history could not be read: \(error.localizedDescription)"
        }
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(entries)
            guard data.count <= 256 * 1024 else {
                status = "Clipboard history exceeded its local size limit."
                return
            }
            defaults.set(data, forKey: storageKey)
        } catch {
            status = "Clipboard history could not be saved: \(error.localizedDescription)"
        }
    }
}
