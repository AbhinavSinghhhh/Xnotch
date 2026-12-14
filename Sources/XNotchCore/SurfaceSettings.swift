import Combine
import CoreGraphics
import Foundation

public enum AppearanceMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }
}

public enum ThemePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case minimal
    case native
    case glass
    case oledDark
    case highContrast

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .minimal: "Minimal"
        case .native: "Native"
        case .glass: "Glass"
        case .oledDark: "OLED Dark"
        case .highContrast: "High Contrast"
        }
    }

    public var accentHex: String {
        switch self {
        case .minimal: "#B7B7C2"
        case .native: "#8C7BFF"
        case .glass: "#77D6FF"
        case .oledDark: "#A78BFA"
        case .highContrast: "#FFD60A"
        }
    }
}

public struct SurfaceSettings: Codable, Equatable, Sendable {
    public var appearance: AppearanceMode
    public var preset: ThemePreset
    public var opacity: Double
    public var glassIntensity: Double
    public var cornerRadius: Double
    public var reducedMotion: Bool

    public init(
        appearance: AppearanceMode = .system,
        preset: ThemePreset = .native,
        opacity: Double = 0.96,
        glassIntensity: Double = 0.65,
        cornerRadius: Double = 28,
        reducedMotion: Bool = false
    ) {
        self.appearance = appearance
        self.preset = preset
        self.opacity = Self.clamp(opacity, to: 0.35...1)
        self.glassIntensity = Self.clamp(glassIntensity, to: 0...1)
        self.cornerRadius = Self.clamp(cornerRadius, to: 12...48)
        self.reducedMotion = reducedMotion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            appearance: try container.decode(AppearanceMode.self, forKey: .appearance),
            preset: try container.decode(ThemePreset.self, forKey: .preset),
            opacity: try container.decode(Double.self, forKey: .opacity),
            glassIntensity: try container.decode(Double.self, forKey: .glassIntensity),
            cornerRadius: try container.decode(Double.self, forKey: .cornerRadius),
            reducedMotion: try container.decode(Bool.self, forKey: .reducedMotion)
        )
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

public enum FloatingSurfaceGeometry {
    public static func frame(
        in visibleFrame: CGRect,
        width: CGFloat = 360,
        height: CGFloat = 78,
        topInset: CGFloat = 8,
        horizontalInset: CGFloat = 12
    ) -> CGRect {
        let safeWidth = max(CGFloat(1), visibleFrame.size.width - horizontalInset * 2)
        let boundedWidth = min(width, safeWidth)
        let originX = visibleFrame.midX - boundedWidth / 2
        let originY = visibleFrame.maxY - height - topInset
        return CGRect(x: originX, y: originY, width: boundedWidth, height: height)
    }

    public static func topCenterFrame(
        in screenFrame: CGRect,
        width: CGFloat,
        height: CGFloat
    ) -> CGRect {
        let boundedWidth = min(max(width, 1), max(screenFrame.width, 1))
        return CGRect(
            x: screenFrame.midX - boundedWidth / 2,
            y: screenFrame.maxY - height,
            width: boundedWidth,
            height: height
        )
    }

    public static func hoverTriggerFrame(
        in screenFrame: CGRect,
        width: CGFloat,
        height: CGFloat = 16
    ) -> CGRect {
        topCenterFrame(in: screenFrame, width: width, height: height)
    }
}

@MainActor
public final class CountdownTimerStore: ObservableObject {
    @Published public private(set) var deadline: Date?
    @Published public private(set) var remainingSeconds: Int
    @Published public private(set) var hasFinished = false

    private let defaults: UserDefaults
    private let now: () -> Date
    private let onFinish: () -> Void
    private let storageKey = "countdown.deadline"
    private var expirationTask: Task<Void, Never>?

    public var isRunning: Bool { deadline != nil }

    public init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        onFinish: @escaping () -> Void = {}
    ) {
        self.defaults = defaults
        self.now = now
        self.onFinish = onFinish

        if let storedDeadline = defaults.object(forKey: storageKey) as? Date,
           storedDeadline > now() {
            deadline = storedDeadline
            remainingSeconds = max(1, Int(ceil(storedDeadline.timeIntervalSince(now()))))
            scheduleExpiration(at: storedDeadline)
        } else {
            deadline = nil
            remainingSeconds = 0
            defaults.removeObject(forKey: storageKey)
        }
    }

    deinit {
        expirationTask?.cancel()
    }

    public func start(minutes: Int) {
        let duration = min(max(minutes, 1), 24 * 60)
        start(seconds: duration * 60)
    }

    public func start(hours: Int, minutes: Int, seconds: Int) {
        let safeHours = min(max(hours, 0), 24)
        let safeMinutes = min(max(minutes, 0), 59)
        let safeSeconds = min(max(seconds, 0), 59)
        let duration = min(safeHours * 3_600 + safeMinutes * 60 + safeSeconds, 24 * 3_600)
        start(seconds: duration)
    }

    public func start(seconds: Int) {
        let duration = min(max(seconds, 1), 24 * 3_600)
        let newDeadline = now().addingTimeInterval(TimeInterval(duration))
        deadline = newDeadline
        remainingSeconds = duration
        hasFinished = false
        defaults.set(newDeadline, forKey: storageKey)
        scheduleExpiration(at: newDeadline)
    }

    public func cancel() {
        expirationTask?.cancel()
        expirationTask = nil
        deadline = nil
        remainingSeconds = 0
        hasFinished = false
        defaults.removeObject(forKey: storageKey)
    }

    public func refresh() {
        guard let deadline else {
            remainingSeconds = 0
            return
        }

        let seconds = Int(ceil(deadline.timeIntervalSince(now())))
        guard seconds > 0 else {
            expirationTask?.cancel()
            expirationTask = nil
            self.deadline = nil
            remainingSeconds = 0
            hasFinished = true
            defaults.removeObject(forKey: storageKey)
            onFinish()
            return
        }
        remainingSeconds = seconds
    }

    private func scheduleExpiration(at deadline: Date) {
        expirationTask?.cancel()
        let delay = max(0, deadline.timeIntervalSince(now()))
        expirationTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard let self, self.deadline == deadline else { return }
            self.expirationTask = nil
            self.refresh()
        }
    }

    public var formattedRemaining: String {
        let minutes = remainingSeconds / 60
        let seconds = remainingSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

public struct ShelfFile: Identifiable, Equatable, Sendable {
    public let path: String

    public var id: String { path }
    public var url: URL { URL(fileURLWithPath: path) }

    public init(path: String) {
        self.path = path
    }
}

@MainActor
public final class FileShelfStore: ObservableObject {
    @Published public private(set) var files: [ShelfFile]

    private let defaults: UserDefaults
    private let storageKey = "fileShelf.paths"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.files = (defaults.stringArray(forKey: storageKey) ?? [])
            .filter { !$0.isEmpty }
            .map(ShelfFile.init(path:))
    }

    public func add(urls: [URL]) {
        var knownPaths = Set(files.map(\.path))
        for url in urls where url.isFileURL {
            let path = url.standardizedFileURL.path
            guard !path.isEmpty, knownPaths.insert(path).inserted else { continue }
            files.append(ShelfFile(path: path))
        }
        persist()
    }

    public func remove(_ file: ShelfFile) {
        files.removeAll { $0.id == file.id }
        persist()
    }

    private func persist() {
        defaults.set(files.map(\.path), forKey: storageKey)
    }
}
