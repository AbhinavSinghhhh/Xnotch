import CoreGraphics
import ImageIO
@preconcurrency import ScreenCaptureKit
import UniformTypeIdentifiers

enum ScreenshotCaptureError: LocalizedError {
    case permissionRequired
    case noDisplay
    case imageEncodingFailed
    case desktopUnavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired:
            "Allow XNotch in System Settings → Privacy & Security → Screen Recording, restart XNotch if prompted, then try again."
        case .noDisplay:
            "No display is available to capture."
        case .imageEncodingFailed:
            "The screenshot could not be encoded as PNG."
        case .desktopUnavailable:
            "The Desktop folder is unavailable."
        }
    }
}

enum ScreenshotCaptureService {
    static func captureMainDisplayToDesktop() async throws -> URL {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw ScreenshotCaptureError.permissionRequired
        }

        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() })
                ?? content.displays.first else {
            throw ScreenshotCaptureError.noDisplay
        }

        let xnotchWindows = content.windows.filter {
            $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        }
        let filter = SCContentFilter(display: display, excludingWindows: xnotchWindows)
        let configuration = SCStreamConfiguration()
        configuration.width = display.width
        configuration.height = display.height
        configuration.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
        let capturedImage = CapturedImage(image: image)
        return try await Task.detached(priority: .userInitiated) {
            try Self.writePNG(capturedImage.image)
        }.value
    }

    private static func writePNG(_ image: CGImage) throws -> URL {
        guard let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else {
            throw ScreenshotCaptureError.desktopUnavailable
        }
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)

        let destination = uniqueScreenshotURL(in: desktop)
        let partial = desktop.appendingPathComponent(".xnotch-screenshot-\(UUID().uuidString).png")
        defer {
            if FileManager.default.fileExists(atPath: partial.path) {
                try? FileManager.default.removeItem(at: partial)
            }
        }
        guard let imageDestination = CGImageDestinationCreateWithURL(
            partial as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw ScreenshotCaptureError.imageEncodingFailed
        }
        CGImageDestinationAddImage(imageDestination, image, nil)
        guard CGImageDestinationFinalize(imageDestination) else {
            throw ScreenshotCaptureError.imageEncodingFailed
        }
        try FileManager.default.moveItem(at: partial, to: destination)
        return destination
    }

    private static func uniqueScreenshotURL(in directory: URL) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let baseName = "XNotch Screenshot \(formatter.string(from: .now))"
        var candidate = directory.appendingPathComponent("\(baseName).png")
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName) \(suffix).png")
            suffix += 1
        }
        return candidate
    }
}

private struct CapturedImage: @unchecked Sendable {
    let image: CGImage
}
