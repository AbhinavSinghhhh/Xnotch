import XCTest
@testable import XNotchCore

final class ScreenshotLibraryTests: XCTestCase {
    func testImportDeduplicatesThenRenameDeleteAndUndoPersist() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("XNotchScreenshotTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sources = root.appendingPathComponent("Sources", isDirectory: true)
        let libraryFolder = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)

        let first = sources.appendingPathComponent("Screen Shot.png")
        let duplicate = sources.appendingPathComponent("Copy.png")
        try Data("local screenshot bytes".utf8).write(to: first)
        try Data("local screenshot bytes".utf8).write(to: duplicate)

        let library = ScreenshotLibrary(directoryURL: libraryFolder)
        _ = try await library.load()
        var snapshot = try await library.importFiles([first, duplicate])
        XCTAssertEqual(snapshot.records.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))

        let record = try XCTUnwrap(snapshot.records.first)
        snapshot = try await library.rename(id: record.id, to: "Morning")
        XCTAssertEqual(snapshot.records.first?.filename, "Morning.png")
        snapshot = try await library.toggleFavorite(id: record.id)
        XCTAssertTrue(snapshot.records.first?.isFavorite == true)

        snapshot = try await library.delete(id: record.id)
        XCTAssertTrue(snapshot.records.isEmpty)
        XCTAssertTrue(snapshot.canUndo)

        let restartedLibrary = ScreenshotLibrary(directoryURL: libraryFolder)
        let restoredAfterRestart = try await restartedLibrary.load()
        XCTAssertTrue(restoredAfterRestart.canUndo)
        let restored = try await restartedLibrary.undoLastDelete()
        XCTAssertEqual(restored.records.first?.filename, "Morning.png")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: libraryFolder.appendingPathComponent("Morning.png").path
        ))
    }

    func testImportUsesCollisionSafeNamesForDifferentImages() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("XNotchScreenshotTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let firstFolder = root.appendingPathComponent("First", isDirectory: true)
        let secondFolder = root.appendingPathComponent("Second", isDirectory: true)
        let libraryFolder = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: firstFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondFolder, withIntermediateDirectories: true)

        let first = firstFolder.appendingPathComponent("Shot.png")
        let second = secondFolder.appendingPathComponent("Shot.png")
        try Data("image one".utf8).write(to: first)
        try Data("image two".utf8).write(to: second)

        let library = ScreenshotLibrary(directoryURL: libraryFolder)
        _ = try await library.load()
        let snapshot = try await library.importFiles([first, second])
        XCTAssertEqual(Set(snapshot.records.map(\.filename)), ["Shot.png", "Shot 2.png"])
    }

    func testLoadRecoversFinishedCopyAndRemovesInterruptedPartial() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("XNotchScreenshotTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let orphan = root.appendingPathComponent("Recovered.png")
        let partial = root.appendingPathComponent(".xnotch-import-interrupted")
        try Data("finished copy".utf8).write(to: orphan)
        try Data("partial copy".utf8).write(to: partial)

        let snapshot = try await ScreenshotLibrary(directoryURL: root).load()
        XCTAssertEqual(snapshot.records.map(\.filename), ["Recovered.png"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: partial.path))
    }

    func testCorruptIndexIsReportedWithoutBeingOverwritten() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("XNotchScreenshotTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let index = root.appendingPathComponent("library.json")
        let invalidData = Data("{invalid".utf8)
        try invalidData.write(to: index)

        do {
            _ = try await ScreenshotLibrary(directoryURL: root).load()
            XCTFail("Corrupt index should be surfaced")
        } catch {
            XCTAssertEqual(error as? ScreenshotLibraryError, .corruptIndex)
        }
        XCTAssertEqual(try Data(contentsOf: index), invalidData)
    }
}
