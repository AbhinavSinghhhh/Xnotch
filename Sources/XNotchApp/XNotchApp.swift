import AppKit
import SwiftUI
import XNotchCore

@main
struct XNotchApp: App {
    @State private var selectedSection: AppSection? = .overview
    @StateObject private var timer: CountdownTimerStore
    @StateObject private var fileShelf = FileShelfStore()
    @StateObject private var islandController = IslandPanelController()
    @StateObject private var cameraController = CameraStudioController()
    @StateObject private var eventKitController = EventKitController()

    init() {
        // Start the shared weather scheduler at launch rather than waiting for
        // a weather screen or the expanded island to create it.
        _ = WeatherStore.shared
        _timer = StateObject(wrappedValue: CountdownTimerStore(onFinish: {
            if let sound = NSSound(named: NSSound.Name("Glass")) {
                sound.play()
            } else {
                NSSound.beep()
            }
        }))
    }

    var body: some Scene {
        WindowGroup("XNotch", id: "main") {
            AppShellView(selectedSection: $selectedSection)
                .frame(minWidth: 760, minHeight: 540)
                .environmentObject(timer)
                .environmentObject(fileShelf)
                .environmentObject(islandController.screenshotLibrary)
                .environmentObject(islandController)
                .environmentObject(cameraController)
                .environmentObject(eventKitController)
        }
        .windowResizability(.contentMinSize)

        MenuBarExtra("XNotch", systemImage: "sparkle") {
            MenuBarView(selectedSection: $selectedSection)
                .environmentObject(timer)
                .environmentObject(fileShelf)
                .environmentObject(islandController.screenshotLibrary)
                .environmentObject(islandController)
                .environmentObject(islandController.clipboardHistory)
                .environmentObject(cameraController)
                .environmentObject(eventKitController)
        }
        .menuBarExtraStyle(.window)
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case overview
    case appearance
    case timers
    case fileShelf
    case screenshots
    case weather
    case system
    case camera
    case calendar
    case privacy
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .appearance: "Appearance"
        case .timers: "Timers"
        case .fileShelf: "File Shelf"
        case .screenshots: "Screenshots"
        case .weather: "Weather"
        case .system: "System"
        case .camera: "Mirror"
        case .calendar: "Calendar"
        case .privacy: "Privacy"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .appearance: "paintpalette"
        case .timers: "timer"
        case .fileShelf: "tray"
        case .screenshots: "photo.on.rectangle"
        case .weather: "cloud.sun"
        case .system: "slider.horizontal.3"
        case .camera: "camera"
        case .calendar: "calendar"
        case .privacy: "hand.raised"
        case .about: "info.circle"
        }
    }
}
