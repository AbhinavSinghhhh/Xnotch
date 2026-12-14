import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XNotchCore

struct FileShelfView: View {
    @EnvironmentObject private var shelf: FileShelfStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keep a few files close.")
                        .font(.title2.bold())
                    Text("Only the files you add are listed. Removing an item never deletes the original.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Add Files", systemImage: "plus") {
                    addFiles()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(22)

            if shelf.files.isEmpty {
                ContentUnavailableView(
                    "Your shelf is empty",
                    systemImage: "tray",
                    description: Text("Add files with the picker or drop files here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .dropDestination(for: URL.self) { urls, _ in
                    add(urls)
                }
            } else {
                List {
                    ForEach(shelf.files) { file in
                        ShelfFileRow(file: file) {
                            shelf.remove(file)
                        }
                        .draggable(file.url)
                    }
                }
                .listStyle(.inset)
                .dropDestination(for: URL.self) { urls, _ in
                    add(urls)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .navigationTitle("File Shelf")
    }

    private func add(_ urls: [URL]) -> Bool {
        let files = urls.filter(\.isFileURL)
        shelf.add(urls: files)
        return !files.isEmpty
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.title = "Add files to XNotch"
        panel.prompt = "Add to Shelf"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.item]

        guard panel.runModal() == .OK else { return }
        shelf.add(urls: panel.urls)
    }
}

private struct ShelfFileRow: View {
    let file: ShelfFile
    let remove: () -> Void

    private var exists: Bool {
        FileManager.default.fileExists(atPath: file.path)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                .resizable()
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text(URL(fileURLWithPath: file.path).lastPathComponent)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(exists ? "Stored on this Mac" : "File not found")
                    .font(.caption)
                    .foregroundStyle(exists ? Color.secondary : Color.orange)
            }

            Spacer()

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help("Reveal in Finder")
            .disabled(!exists)
            .accessibilityLabel("Reveal \(file.url.lastPathComponent) in Finder")

            ShareLink(item: file.url) {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.borderless)
            .help("Share file")
            .disabled(!exists)
            .accessibilityLabel("Share \(file.url.lastPathComponent)")

            Button(role: .destructive, action: remove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Remove from shelf")
            .accessibilityLabel("Remove \(file.url.lastPathComponent) from shelf")
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}
