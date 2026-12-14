import CryptoKit
import Foundation

public enum ScreenshotLibraryError: Error, Equatable {
    case unsupportedImage
    case missingFile
    case missingEntry
    case invalidName
    case corruptIndex
    case unsupportedVersion(Int)
    case noUndoAvailable
    case undoFileMissing
}

extension ScreenshotLibraryError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupportedImage: "Choose an image file to add to the screenshot shelf."
        case .missingFile: "The selected image could not be found."
        case .missingEntry: "That screenshot is no longer in the library."
        case .invalidName: "Use a 1–80 character name without path separators."
        case .corruptIndex: "The local screenshot library index is invalid and was not overwritten."
        case .unsupportedVersion(let version): "Screenshot library version \(version) is not supported."
        case .noUndoAvailable: "There is no recent screenshot removal to undo."
        case .undoFileMissing: "The removed screenshot is no longer available to restore."
        }
    }
}

public struct ScreenshotRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public var filename: String
    public let sha256: String
    public let importedAt: Date
    public var isFavorite: Bool

    public var displayName: String {
        URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
    }

    public var fileExtension: String {
        URL(fileURLWithPath: filename).pathExtension
    }
}

public struct ScreenshotLibrarySnapshot: Sendable {
    public let records: [ScreenshotRecord]
    public let canUndo: Bool
    public let directoryURL: URL
}

public actor ScreenshotLibrary {
    public static let currentVersion = 1

    private let directoryURL: URL
    private let undoDirectoryURL: URL
    private let indexURL: URL
    private var records: [ScreenshotRecord] = []
    private var deletedRecords: [DeletedScreenshot] = []
    private var isLoaded = false

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
        self.undoDirectoryURL = directoryURL.appendingPathComponent(".Undo", isDirectory: true)
        self.indexURL = directoryURL.appendingPathComponent("library.json")
    }

    public func load() throws -> ScreenshotLibrarySnapshot {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: undoDirectoryURL, withIntermediateDirectories: true)

        if FileManager.default.fileExists(atPath: indexURL.path) {
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: indexURL.path)
                guard let size = attributes[.size] as? NSNumber,
                      size.uint64Value <= 16 * 1024 * 1024 else {
                    throw ScreenshotLibraryError.corruptIndex
                }
                let index = try JSONDecoder().decode(
                    ScreenshotIndex.self,
                    from: Data(contentsOf: indexURL)
                )
                guard index.version == Self.currentVersion else {
                    throw ScreenshotLibraryError.unsupportedVersion(index.version)
                }
                records = index.records
                deletedRecords = index.deleted
                try validateIndex()
            } catch let error as ScreenshotLibraryError {
                throw error
            } catch {
                throw ScreenshotLibraryError.corruptIndex
            }
        }

        try recoverInterruptedImports()
        isLoaded = true
        return snapshot()
    }

    public func importFiles(_ urls: [URL]) throws -> ScreenshotLibrarySnapshot {
        try ensureLoaded()
        let originalRecords = records
        var createdFiles: [URL] = []

        do {
            for sourceURL in urls {
                guard sourceURL.isFileURL,
                      FileManager.default.fileExists(atPath: sourceURL.path),
                      Self.supportedExtensions.contains(sourceURL.pathExtension.lowercased()) else {
                    throw ScreenshotLibraryError.unsupportedImage
                }

                let hash = try Self.sha256(of: sourceURL)
                guard !records.contains(where: { $0.sha256 == hash }) else { continue }

                let filename = collisionSafeFilename(sourceURL.lastPathComponent)
                let partialURL = directoryURL.appendingPathComponent(".xnotch-import-\(UUID().uuidString)")
                let destinationURL = directoryURL.appendingPathComponent(filename)
                do {
                    try FileManager.default.copyItem(at: sourceURL, to: partialURL)
                    try FileManager.default.moveItem(at: partialURL, to: destinationURL)
                } catch {
                    try? FileManager.default.removeItem(at: partialURL)
                    throw error
                }
                createdFiles.append(destinationURL)
                records.append(
                    ScreenshotRecord(
                        id: UUID().uuidString,
                        filename: filename,
                        sha256: hash,
                        importedAt: .now,
                        isFavorite: false
                    )
                )
            }
            try persistIndex()
        } catch {
            for file in createdFiles {
                try? FileManager.default.removeItem(at: file)
            }
            records = originalRecords
            throw error
        }
        return snapshot()
    }

    public func toggleFavorite(id: String) throws -> ScreenshotLibrarySnapshot {
        try ensureLoaded()
        guard let index = records.firstIndex(where: { $0.id == id }) else {
            throw ScreenshotLibraryError.missingEntry
        }
        records[index].isFavorite.toggle()
        try persistIndex()
        return snapshot()
    }

    public func rename(id: String, to requestedName: String) throws -> ScreenshotLibrarySnapshot {
        try ensureLoaded()
        guard let index = records.firstIndex(where: { $0.id == id }) else {
            throw ScreenshotLibraryError.missingEntry
        }

        let name = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidName(name) else { throw ScreenshotLibraryError.invalidName }
        let record = records[index]
        let requestedFilename = "\(name).\(record.fileExtension)"
        guard requestedFilename != record.filename else { return snapshot() }
        let newFilename = collisionSafeFilename(requestedFilename, excluding: record.id)
        let source = directoryURL.appendingPathComponent(record.filename)
        let destination = directoryURL.appendingPathComponent(newFilename)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw ScreenshotLibraryError.missingFile
        }

        try FileManager.default.moveItem(at: source, to: destination)
        records[index].filename = newFilename
        do {
            try persistIndex()
        } catch {
            records[index].filename = record.filename
            try? FileManager.default.moveItem(at: destination, to: source)
            throw error
        }
        return snapshot()
    }

    public func delete(id: String) throws -> ScreenshotLibrarySnapshot {
        try ensureLoaded()
        guard let index = records.firstIndex(where: { $0.id == id }) else {
            throw ScreenshotLibraryError.missingEntry
        }

        let record = records[index]
        let source = directoryURL.appendingPathComponent(record.filename)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw ScreenshotLibraryError.missingFile
        }
        let trashFilename = "\(record.id)-\(UUID().uuidString)-\(record.filename)"
        let trashURL = undoDirectoryURL.appendingPathComponent(trashFilename)
        try FileManager.default.moveItem(at: source, to: trashURL)
        records.remove(at: index)
        deletedRecords.append(
            DeletedScreenshot(record: record, trashFilename: trashFilename, deletedAt: .now)
        )
        do {
            try persistIndex()
        } catch {
            deletedRecords.removeLast()
            records.insert(record, at: index)
            try? FileManager.default.moveItem(at: trashURL, to: source)
            throw error
        }
        return snapshot()
    }

    public func undoLastDelete() throws -> ScreenshotLibrarySnapshot {
        try ensureLoaded()
        guard let deleted = deletedRecords.last else {
            throw ScreenshotLibraryError.noUndoAvailable
        }

        let trashedURL = undoDirectoryURL.appendingPathComponent(deleted.trashFilename)
        guard FileManager.default.fileExists(atPath: trashedURL.path) else {
            throw ScreenshotLibraryError.undoFileMissing
        }
        let filename = collisionSafeFilename(deleted.record.filename)
        let restoredURL = directoryURL.appendingPathComponent(filename)
        try FileManager.default.moveItem(at: trashedURL, to: restoredURL)
        deletedRecords.removeLast()
        var restoredRecord = deleted.record
        restoredRecord.filename = filename
        records.append(restoredRecord)
        do {
            try persistIndex()
        } catch {
            records.removeAll { $0.id == restoredRecord.id }
            deletedRecords.append(deleted)
            try? FileManager.default.moveItem(at: restoredURL, to: trashedURL)
            throw error
        }
        return snapshot()
    }

    public func snapshot() -> ScreenshotLibrarySnapshot {
        ScreenshotLibrarySnapshot(
            records: records.sorted {
                if $0.isFavorite != $1.isFavorite { return $0.isFavorite }
                return $0.importedAt > $1.importedAt
            },
            canUndo: !deletedRecords.isEmpty,
            directoryURL: directoryURL
        )
    }

    private static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "tif", "tiff", "bmp", "gif", "webp"
    ]

    private func ensureLoaded() throws {
        if !isLoaded { _ = try load() }
    }

    private func validateIndex() throws {
        let ids = records.map(\.id)
        let filenames = records.map(\.filename)
        guard Set(ids).count == ids.count,
              Set(filenames).count == filenames.count,
              records.allSatisfy(Self.isValidRecord),
              deletedRecords.allSatisfy({
                  $0.trashFilename == URL(fileURLWithPath: $0.trashFilename).lastPathComponent
                  && $0.trashFilename.hasPrefix("\($0.record.id)-")
                  && Self.isValidRecord($0.record)
              }) else {
            throw ScreenshotLibraryError.corruptIndex
        }
    }

    private func recoverInterruptedImports() throws {
        let contents = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        )
        var indexChanged = false

        for item in contents where item.lastPathComponent.hasPrefix(".xnotch-import-") {
            try FileManager.default.removeItem(at: item)
        }

        let knownNames = Set(records.map(\.filename))
        var knownHashes = Set(records.map(\.sha256))
        for item in contents {
            let filename = item.lastPathComponent
            guard !knownNames.contains(filename),
                  Self.supportedExtensions.contains(item.pathExtension.lowercased()) else {
                continue
            }
            let values = try item.resourceValues(forKeys: [.isDirectoryKey])
            guard values.isDirectory != true else { continue }
            let hash = try Self.sha256(of: item)
            guard knownHashes.insert(hash).inserted else { continue }
            records.append(
                ScreenshotRecord(
                    id: UUID().uuidString,
                    filename: filename,
                    sha256: hash,
                    importedAt: .now,
                    isFavorite: false
                )
            )
            indexChanged = true
        }
        if indexChanged { try persistIndex() }
    }

    private func collisionSafeFilename(_ requested: String, excluding id: String? = nil) -> String {
        let requestedURL = URL(fileURLWithPath: requested)
        let base = requestedURL.deletingPathExtension().lastPathComponent
        let ext = requestedURL.pathExtension.lowercased()
        var candidate = "\(base).\(ext)"
        var suffix = 2
        while FileManager.default.fileExists(atPath: directoryURL.appendingPathComponent(candidate).path)
            || records.contains(where: { $0.id != id && $0.filename == candidate }) {
            candidate = "\(base) \(suffix).\(ext)"
            suffix += 1
        }
        return candidate
    }

    private func persistIndex() throws {
        let index = ScreenshotIndex(
            version: Self.currentVersion,
            records: records,
            deleted: deletedRecords
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(index).write(to: indexURL, options: .atomic)
    }

    private static func isValidName(_ name: String) -> Bool {
        !name.isEmpty
            && name.count <= 80
            && !name.contains("/")
            && !name.contains(":")
            && !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }

    private static func isValidRecord(_ record: ScreenshotRecord) -> Bool {
        record.id.count <= 64
            && record.filename == URL(fileURLWithPath: record.filename).lastPathComponent
            && supportedExtensions.contains(record.fileExtension.lowercased())
            && record.sha256.count == 64
            && record.sha256.allSatisfy(\.isHexDigit)
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

private struct ScreenshotIndex: Codable {
    let version: Int
    let records: [ScreenshotRecord]
    let deleted: [DeletedScreenshot]
}

private struct DeletedScreenshot: Codable {
    let record: ScreenshotRecord
    let trashFilename: String
    let deletedAt: Date
}
