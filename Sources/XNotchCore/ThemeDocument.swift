import Foundation

public enum ThemeDocumentError: Error, Equatable {
    case invalidName
    case unsupportedVersion(Int)
}

extension ThemeDocumentError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidName:
            "Theme names must contain 1–48 printable characters."
        case .unsupportedVersion(let version):
            "Theme file version \(version) is not supported."
        }
    }
}

public struct ThemeDocument: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public let version: Int
    public let name: String
    public let settings: SurfaceSettings

    public init(name: String, settings: SurfaceSettings) throws {
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidName(normalizedName) else {
            throw ThemeDocumentError.invalidName
        }
        self.version = Self.currentVersion
        self.name = normalizedName
        self.settings = settings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard version == Self.currentVersion else {
            throw ThemeDocumentError.unsupportedVersion(version)
        }
        let name = try container.decode(String.self, forKey: .name)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidName(name) else {
            throw ThemeDocumentError.invalidName
        }
        self.version = version
        self.name = name
        self.settings = try container.decode(SurfaceSettings.self, forKey: .settings)
    }

    private static func isValidName(_ name: String) -> Bool {
        !name.isEmpty
            && name.count <= 48
            && !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }
}
