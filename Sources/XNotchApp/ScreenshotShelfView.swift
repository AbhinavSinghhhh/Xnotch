import AppKit
import QuickLook
import SwiftUI
import XNotchCore

struct ScreenshotShelfView: View {
    @EnvironmentObject private var library: ScreenshotLibraryStore
    @State private var selectedIDs: Set<String> = []
    @State private var renameRecord: ScreenshotRecord?
    @State private var renameText = ""
    @State private var quickLookURL: URL?

    private var selectedRecord: ScreenshotRecord? {
        guard selectedIDs.count == 1, let id = selectedIDs.first else { return nil }
        return library.snapshot?.records.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your screenshots, kept local.")
                        .font(.title2.bold())
                    Text("Import copies only the images you select into XNotch storage.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if library.snapshot?.canUndo == true {
                    Button("Undo Remove", systemImage: "arrow.uturn.backward") {
                        library.undoDelete()
                        selectedIDs.removeAll()
                    }
                    .disabled(library.isWorking)
                }
                Button("Import Screenshots", systemImage: "plus") {
                    importScreenshots()
                }
                .buttonStyle(.borderedProminent)
                .disabled(library.isWorking)
            }
            .padding(22)

            if library.snapshot?.records.isEmpty != false {
                ContentUnavailableView(
                    "No screenshots yet",
                    systemImage: "photo.on.rectangle",
                    description: Text(library.status)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .dropDestination(for: URL.self) { urls, _ in
                    library.importFiles(urls)
                    return !urls.isEmpty
                }
            } else {
                HStack(spacing: 12) {
                    Text("\(library.snapshot?.records.count ?? 0) items")
                        .foregroundStyle(.secondary)
                    if !selectedIDs.isEmpty {
                        Text("\(selectedIDs.count) selected")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let record = selectedRecord {
                        Button("Quick Look", systemImage: "eye") {
                            quickLookURL = library.url(for: record)
                        }
                        Button("Rename", systemImage: "pencil") {
                            renameRecord = record
                            renameText = record.displayName
                        }
                        Button(record.isFavorite ? "Unfavorite" : "Favorite",
                               systemImage: record.isFavorite ? "star.slash" : "star") {
                            library.toggleFavorite(id: record.id)
                        }
                    }
                    if selectedIDs.count == 1, let record = selectedRecord {
                        ShareLink(item: library.url(for: record)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        Button("Reveal in Finder", systemImage: "folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([library.url(for: record)])
                        }
                    }
                    if !selectedIDs.isEmpty {
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            library.delete(ids: selectedIDs)
                            selectedIDs.removeAll()
                        }
                        .disabled(library.isWorking)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 12)

                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14)],
                        spacing: 14
                    ) {
                        ForEach(library.snapshot?.records ?? []) { record in
                            ScreenshotCard(
                                record: record,
                                url: library.url(for: record),
                                isSelected: selectedIDs.contains(record.id),
                                select: { toggleSelection(record.id) },
                                quickLook: { quickLookURL = library.url(for: record) }
                            )
                        }
                    }
                    .padding(22)
                }
                .quickLookPreview($quickLookURL)
            }

            HStack(spacing: 6) {
                Image(systemName: "internaldrive")
                Text(library.status)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
        }
        .navigationTitle("Screenshots")
        .onAppear { library.load() }
        .alert("Rename Screenshot", isPresented: Binding(
            get: { renameRecord != nil },
            set: { if !$0 { renameRecord = nil } }
        )) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let record = renameRecord {
                    library.rename(id: record.id, to: renameText)
                }
                renameRecord = nil
            }
            Button("Cancel", role: .cancel) { renameRecord = nil }
        } message: {
            Text("The file extension is preserved.")
        }
        .alert("Screenshot Shelf", isPresented: Binding(
            get: { library.errorMessage != nil },
            set: { if !$0 { library.errorMessage = nil } }
        )) {
            Button("OK") { library.errorMessage = nil }
        } message: {
            Text(library.errorMessage ?? "")
        }
    }

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func importScreenshots() {
        let panel = NSOpenPanel()
        panel.title = "Import screenshots into XNotch"
        panel.prompt = "Import"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .bmp, .gif, .webP]
        guard panel.runModal() == .OK else { return }
        library.importFiles(panel.urls)
    }
}

private struct ScreenshotCard: View {
    let record: ScreenshotRecord
    let url: URL
    let isSelected: Bool
    let select: () -> Void
    let quickLook: () -> Void

    private var image: NSImage? {
        NSImage(contentsOf: url)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                    } else {
                        ContentUnavailableView("Unavailable", systemImage: "photo")
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 130)
                .background(.quaternary)
                .clipShape(RoundedRectangle(cornerRadius: 9))

                if record.isFavorite {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.yellow)
                        .padding(8)
                }
            }

            Text(record.displayName)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(record.importedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(9)
        .background(isSelected ? Color.accentColor.opacity(0.13) : Color.clear)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { select() }
        .onTapGesture(count: 2, perform: quickLook)
        .draggable(url)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(record.displayName), \(record.isFavorite ? "favorite" : "not favorite")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button("Quick Look", systemImage: "eye", action: quickLook)
            Button("Reveal in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }
}

@MainActor
final class ScreenshotLibraryStore: ObservableObject {
    @Published private(set) var snapshot: ScreenshotLibrarySnapshot?
    @Published private(set) var isWorking = false
    @Published var errorMessage: String?
    @Published private(set) var status = "Loading local screenshot library…"

    let storageLocation: String
    private let library: ScreenshotLibrary

    init() {
        let supportURL = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        let folder = supportURL.appendingPathComponent("XNotch/Screenshots", isDirectory: true)
        storageLocation = folder.path
        library = ScreenshotLibrary(directoryURL: folder)
    }

    func url(for record: ScreenshotRecord) -> URL {
        (snapshot?.directoryURL ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent(record.filename)
    }

    func load() {
        perform { self.snapshot = try await self.library.load() }
    }

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        perform { self.snapshot = try await self.library.importFiles(urls) }
    }

    func importCapture(_ url: URL) async throws {
        do {
            snapshot = try await library.importFiles([url])
            status = snapshot?.directoryURL.path ?? storageLocation
        } catch {
            errorMessage = error.localizedDescription
            status = "Local library action failed."
            throw error
        }
    }

    func toggleFavorite(id: String) {
        perform { self.snapshot = try await self.library.toggleFavorite(id: id) }
    }

    func rename(id: String, to name: String) {
        perform { self.snapshot = try await self.library.rename(id: id, to: name) }
    }

    func delete(ids: Set<String>) {
        perform {
            for id in ids {
                self.snapshot = try await self.library.delete(id: id)
            }
        }
    }

    func undoDelete() {
        perform { self.snapshot = try await self.library.undoLastDelete() }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await operation()
                if let directory = snapshot?.directoryURL {
                    status = directory.path
                }
            } catch {
                errorMessage = error.localizedDescription
                status = "Local library action failed."
            }
        }
    }
}
