import AppKit
import QuartzCore
import SwiftUI
import XNotchCore

struct IslandDisplayOption: Identifiable, Equatable {
    /// Persistent Core Graphics display UUID, or an empty string for automatic selection.
    let id: String
    let name: String
    let detail: String
    let hasPhysicalNotch: Bool
}

@MainActor
final class IslandPanelController: NSObject, ObservableObject {
    @Published private(set) var isVisible = false
    /// Hover mode is armed and the surface is hidden behind its top-edge trigger.
    @Published private(set) var isCollapsed = false
    @Published private(set) var isDashboardOpen = false
    @Published private(set) var hasPendingDroppedFiles = false
    @Published private(set) var revealOnHover: Bool
    @Published private(set) var surfaceWidth: CGFloat
    @Published private(set) var surfaceHeight: CGFloat
    @Published private(set) var displayOptions: [IslandDisplayOption] = []
    @Published private(set) var selectedDisplayUUID: String
    @Published private(set) var activeDisplayName = "No display"

    let clipboardHistory = ClipboardHistoryStore()
    let screenshotLibrary = ScreenshotLibraryStore()

    private(set) var panel: FloatingIslandPanel?
    private var mirrorPreviewPanel: MirrorPreviewPanel?
    private var cachedScreen: NSScreen?
    private var cachedGeometry = NotchDisplayGeometry(frame: .zero, visibleFrame: .zero)
    private var hoverTimer: Timer?
    private var hoverCollapseWorkItem: DispatchWorkItem?
    private var hoverCollapseSuspensions = 0
    /// Becomes true once the pointer has visited the open island, so explicitly
    /// opening it from the menu bar does not dismiss it before the user reaches it.
    private var hoverHasEnteredPanel = false
    private var didApplyStartupSettings = false

    private let defaultWidth: CGFloat = 360
    private let defaultHeight: CGFloat = 78
    private let displaySelectionKey = "surface.displayUUID"

    override init() {
        let defaults = UserDefaults.standard
        revealOnHover = defaults.bool(forKey: "surface.revealOnHover")
        surfaceWidth = Self.setting("surface.width", fallback: 360, range: 240...600)
        surfaceHeight = Self.setting("surface.height", fallback: 78, range: 48...160)
        selectedDisplayUUID = defaults.string(forKey: displaySelectionKey) ?? ""
        super.init()
        refreshDisplayEnvironment()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(displayParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Derived layout

    var presentation: IslandPresentation {
        guard isVisible, !isCollapsed else { return .collapsed }
        return isDashboardOpen ? .dashboard : .compact
    }

    /// True when the island is on screen in either the compact or dashboard state.
    var isExpanded: Bool {
        isVisible && !isCollapsed
    }

    var currentLayout: IslandLayout {
        NotchIslandGeometry.layout(
            for: cachedGeometry,
            presentation: presentation,
            width: surfaceWidth,
            compactHeight: surfaceHeight,
            dashboardHeight: NotchIslandGeometry.dashboardHeight(for: cachedGeometry)
        )
    }

    var panelContentWidth: CGFloat { currentLayout.panelFrame.width }
    var panelContentHeight: CGFloat { currentLayout.panelFrame.height }
    var attachedToTopEdge: Bool { currentLayout.attachedToTopEdge }
    var topEdgeInset: CGFloat { currentLayout.topEdgeInset }
    var notchWidth: CGFloat { currentLayout.notchWidth }
    var wingWidth: CGFloat { currentLayout.wingWidth }
    var usesWingChrome: Bool { currentLayout.usesWingChrome }
    var hotZone: CGRect { currentLayout.hotZone }

    // MARK: - Lifecycle

    func prepareForLaunch(
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        guard !didApplyStartupSettings else { return }
        didApplyStartupSettings = true
        refreshSettings()
        refreshDisplayEnvironment()
        guard cachedScreen != nil else { return }

        isVisible = true
        isCollapsed = revealOnHover
        isDashboardOpen = false
        hoverHasEnteredPanel = false
        ensurePanel(timer: timer, shelf: shelf, camera: camera, eventKit: eventKit)
        applyLayout(animated: false, orderFront: true)
        if revealOnHover { startHoverTracking() }
    }

    func toggle(
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        if revealOnHover, isVisible, isCollapsed {
            showDashboard(timer: timer, shelf: shelf, camera: camera, eventKit: eventKit)
        } else if isVisible {
            hide()
        } else {
            showDashboard(timer: timer, shelf: shelf, camera: camera, eventKit: eventKit)
        }
    }

    /// Shows the full dashboard even when hover mode is enabled.
    func showDashboard(
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        refreshSettings()
        refreshDisplayEnvironment()
        guard cachedScreen != nil else { return }
        let wasOnScreen = panel?.isVisible == true
        cancelHoverCollapse()
        isVisible = true
        ensurePanel(timer: timer, shelf: shelf, camera: camera, eventKit: eventKit)
        hoverHasEnteredPanel = wasOnScreen && currentLayout.panelFrame
            .insetBy(dx: -3, dy: -3)
            .contains(NSEvent.mouseLocation)
        transition(dashboardOpen: true, collapsed: false, animated: wasOnScreen)
        // `transition` only resizes; bring the panel back after a previous hide().
        panel?.orderFrontRegardless()
        if revealOnHover { startHoverTracking() }
    }

    func hide() {
        cancelHoverCollapse()
        stopHoverTracking()
        hoverHasEnteredPanel = false
        mirrorPreviewPanel?.orderOut(nil)
        mirrorPreviewPanel = nil
        panel?.orderOut(nil)
        hasPendingDroppedFiles = false
        hoverCollapseSuspensions = 0
        isVisible = false
        isCollapsed = false
        isDashboardOpen = false
    }

    func toggleDashboard() {
        guard isVisible, !isCollapsed else { return }
        transition(dashboardOpen: !isDashboardOpen, collapsed: false, animated: true)
    }

    func showFilesAfterDrop() {
        guard isVisible, panel != nil else { return }
        hasPendingDroppedFiles = true
        cancelHoverCollapse()
        hoverHasEnteredPanel = true
        transition(dashboardOpen: true, collapsed: false, animated: true)
        panel?.orderFrontRegardless()
    }

    func consumeDroppedFilesRequest() {
        hasPendingDroppedFiles = false
    }

    /// Keeps hover mode open while a modal picker, capture, or permission prompt is active.
    func suspendHoverCollapse() {
        hoverCollapseSuspensions += 1
        cancelHoverCollapse()
    }

    func resumeHoverCollapse() {
        hoverCollapseSuspensions = max(0, hoverCollapseSuspensions - 1)
    }

    func setRevealOnHover(
        _ enabled: Bool,
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        guard enabled != revealOnHover else { return }
        revealOnHover = enabled
        UserDefaults.standard.set(enabled, forKey: "surface.revealOnHover")

        if enabled {
            if !isVisible {
                refreshDisplayEnvironment()
                guard cachedScreen != nil else { return }
                isVisible = true
                isCollapsed = true
                isDashboardOpen = false
                hoverHasEnteredPanel = false
                ensurePanel(timer: timer, shelf: shelf, camera: camera, eventKit: eventKit)
                applyLayout(animated: false, orderFront: true)
            } else if !isDashboardOpen {
                let pointerInside = currentLayout.panelFrame.insetBy(dx: -3, dy: -3)
                    .contains(NSEvent.mouseLocation)
                if !pointerInside {
                    cancelHoverCollapse()
                    transition(dashboardOpen: false, collapsed: true, animated: true)
                    hoverHasEnteredPanel = false
                } else {
                    hoverHasEnteredPanel = true
                }
            } else {
                hoverHasEnteredPanel = true
            }
            startHoverTracking()
        } else {
            cancelHoverCollapse()
            stopHoverTracking()
            hoverHasEnteredPanel = false
            if isVisible && isCollapsed {
                transition(dashboardOpen: false, collapsed: false, animated: true)
            }
        }
    }

    func updateSurfaceSize(width: Double, height: Double) {
        surfaceWidth = min(max(CGFloat(width), 240), 600)
        surfaceHeight = min(max(CGFloat(height), 48), 160)
        UserDefaults.standard.set(Double(surfaceWidth), forKey: "surface.width")
        UserDefaults.standard.set(Double(surfaceHeight), forKey: "surface.height")
        if isVisible { applyLayout(animated: false) }
    }

    // MARK: - Displays

    func selectDisplay(uuid: String) {
        let availableIDs = Set(displayOptions.map(\.id))
        let resolved = availableIDs.contains(uuid) ? uuid : ""
        guard resolved != selectedDisplayUUID else { return }
        selectedDisplayUUID = resolved
        UserDefaults.standard.set(resolved, forKey: displaySelectionKey)
        refreshDisplayEnvironment()
        cancelHoverCollapse()
        if isVisible {
            applyLayout(animated: false)
            hoverHasEnteredPanel = !isCollapsed
        }
    }

    @objc private func displayParametersChanged() {
        refreshDisplayEnvironment()
        guard isVisible, panel != nil else { return }
        cancelHoverCollapse()
        applyLayout(animated: false)
        hoverHasEnteredPanel = !isCollapsed
    }

    private func refreshDisplayEnvironment() {
        let screens = NSScreen.screens
        let options = screens.map { screen -> IslandDisplayOption in
            let geometry = screen.xnotchGeometry
            let detail: String
            if let notch = geometry.notchRect {
                detail = "Hardware notch · \(Int(notch.width.rounded())) × \(Int(notch.height.rounded())) pt"
            } else {
                detail = "\(Int(geometry.frame.width)) × \(Int(geometry.frame.height)) pt"
            }
            return IslandDisplayOption(
                id: screen.xnotchDisplayUUID ?? screen.localizedName,
                name: screen.localizedName,
                detail: detail,
                hasPhysicalNotch: geometry.hasPhysicalNotch
            )
        }
        displayOptions = options

        if !selectedDisplayUUID.isEmpty,
           !options.contains(where: { $0.id == selectedDisplayUUID }) {
            selectedDisplayUUID = ""
            UserDefaults.standard.set("", forKey: displaySelectionKey)
        }

        let resolved = resolveScreen(in: screens)
        cachedScreen = resolved
        cachedGeometry = resolved?.xnotchGeometry ?? NotchDisplayGeometry(frame: .zero, visibleFrame: .zero)
        activeDisplayName = resolved?.localizedName ?? "No display"
    }

    private func resolveScreen(in screens: [NSScreen]) -> NSScreen? {
        if !selectedDisplayUUID.isEmpty,
           let selected = screens.first(where: { $0.xnotchDisplayUUID == selectedDisplayUUID }) {
            return selected
        }
        if let main = NSScreen.main, main.xnotchGeometry.hasPhysicalNotch {
            return main
        }
        if let notched = screens.first(where: { $0.xnotchGeometry.hasPhysicalNotch }) {
            return notched
        }
        return NSScreen.main ?? screens.first
    }

    // MARK: - Mirror preview

    func openMirrorPreview(camera: CameraStudioController) {
        if let mirrorPreviewPanel {
            mirrorPreviewPanel.orderFrontRegardless()
            cancelHoverCollapse()
            return
        }
        guard let screen = cachedScreen ?? NSScreen.main ?? NSScreen.screens.first else { return }

        let previewWidth = max(1, min(720, screen.visibleFrame.width - 48))
        let previewHeight = max(1, min(540, screen.visibleFrame.height - 48))
        let frame = CGRect(
            x: screen.visibleFrame.midX - previewWidth / 2,
            y: screen.visibleFrame.midY - previewHeight / 2,
            width: previewWidth,
            height: previewHeight
        )
        let previewPanel = MirrorPreviewPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        previewPanel.level = .floating
        previewPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        previewPanel.backgroundColor = .clear
        previewPanel.isOpaque = false
        previewPanel.hasShadow = true
        previewPanel.hidesOnDeactivate = false
        previewPanel.contentView = NSHostingView(
            rootView: MirrorPreviewPanelView(
                camera: camera,
                onStop: { [weak self, weak camera] in
                    camera?.stop()
                    self?.closeMirrorPreview()
                },
                onClose: { [weak self, weak camera] in
                    camera?.stop()
                    self?.closeMirrorPreview()
                }
            )
        )
        mirrorPreviewPanel = previewPanel
        cancelHoverCollapse()
        previewPanel.orderFrontRegardless()
    }

    func closeMirrorPreview() {
        mirrorPreviewPanel?.orderOut(nil)
        mirrorPreviewPanel = nil
        // The hover timer schedules the collapse once the pointer is outside the island.
    }

    // MARK: - Hover engine

    private func startHoverTracking() {
        guard hoverTimer == nil else { return }
        let timer = Timer(
            timeInterval: 1.0 / 30.0,
            target: self,
            selector: #selector(hoverTick),
            userInfo: nil,
            repeats: true
        )
        hoverTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopHoverTracking() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        cancelHoverCollapse()
    }

    @objc private func hoverTick() {
        guard revealOnHover, isVisible else { return }
        if hoverCollapseSuspensions > 0
            || NSApp.modalWindow != nil
            || mirrorPreviewPanel != nil
            || isEditingText
            || NSEvent.pressedMouseButtons != 0 {
            cancelHoverCollapse()
            return
        }

        let pointer = NSEvent.mouseLocation
        switch presentation {
        case .collapsed:
            if currentLayout.hotZone.contains(pointer) {
                cancelHoverCollapse()
                hoverHasEnteredPanel = true
                transition(dashboardOpen: true, collapsed: false, animated: true)
            }
        case .compact, .dashboard:
            let toleranceFrame = currentLayout.panelFrame.insetBy(dx: -3, dy: -3)
            if toleranceFrame.contains(pointer) {
                hoverHasEnteredPanel = true
                cancelHoverCollapse()
            } else if hoverHasEnteredPanel {
                scheduleHoverCollapseIfNeeded()
            }
        }
    }

    private func scheduleHoverCollapseIfNeeded() {
        guard hoverCollapseWorkItem == nil else { return }
        let delay = Self.setting("surface.hoverDismissDelay", fallback: 3, range: 1...10)
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hoverCollapseWorkItem = nil
            self.collapseAfterHoverLeave()
        }
        hoverCollapseWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private var isEditingText: Bool {
        guard let panel, panel.isKeyWindow else { return false }
        return panel.firstResponder is NSTextView
    }

    private func collapseAfterHoverLeave() {
        guard revealOnHover, isVisible, !isCollapsed, let panel else { return }
        guard hoverCollapseSuspensions == 0,
              NSApp.modalWindow == nil,
              mirrorPreviewPanel == nil,
              !isEditingText,
              NSEvent.pressedMouseButtons == 0 else { return }
        let toleranceFrame = currentLayout.panelFrame.insetBy(dx: -3, dy: -3)
        guard !toleranceFrame.contains(NSEvent.mouseLocation) else { return }
        hoverHasEnteredPanel = false
        transition(dashboardOpen: false, collapsed: true, animated: true)
        panel.orderFrontRegardless()
    }

    private func cancelHoverCollapse() {
        hoverCollapseWorkItem?.cancel()
        hoverCollapseWorkItem = nil
    }

    // MARK: - Panel plumbing

    private func ensurePanel(
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        guard panel == nil else { return }
        let frame = currentLayout.panelFrame
        let panel = FloatingIslandPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        let hostingView = NSHostingView(
            rootView: IslandPanelHostView(
                controller: self,
                timer: timer,
                shelf: shelf,
                camera: camera,
                eventKit: eventKit,
                clipboardHistory: clipboardHistory,
                screenshotLibrary: screenshotLibrary,
                onHide: { [weak self] in self?.hide() }
            )
        )
        hostingView.frame = CGRect(origin: .zero, size: frame.size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView
        self.panel = panel
    }

    private func transition(dashboardOpen: Bool, collapsed: Bool, animated: Bool) {
        let reducedMotion = UserDefaults.standard.bool(forKey: "surface.reducedMotion")
        let changes = {
            self.isDashboardOpen = dashboardOpen
            self.isCollapsed = collapsed
        }
        if animated && !reducedMotion {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                changes()
            }
        } else {
            changes()
        }
        applyLayout(animated: animated)
    }

    private func applyLayout(animated: Bool, orderFront: Bool = false) {
        guard let panel else { return }
        let newFrame = currentLayout.panelFrame
        let reducedMotion = UserDefaults.standard.bool(forKey: "surface.reducedMotion")
        let shouldAnimate = animated && !reducedMotion

        if orderFront && !panel.isVisible {
            panel.setFrame(newFrame, display: false)
            panel.orderFrontRegardless()
            return
        }
        if orderFront { panel.orderFrontRegardless() }

        guard shouldAnimate else {
            panel.setFrame(newFrame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.36
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.85, 0.26, 1.0)
            panel.animator().setFrame(newFrame, display: true)
        }
    }

    private func refreshSettings() {
        revealOnHover = UserDefaults.standard.bool(forKey: "surface.revealOnHover")
        surfaceWidth = Self.setting("surface.width", fallback: defaultWidth, range: 240...600)
        surfaceHeight = Self.setting("surface.height", fallback: defaultHeight, range: 48...160)
        selectedDisplayUUID = UserDefaults.standard.string(forKey: displaySelectionKey) ?? ""
    }

    private static func setting(
        _ key: String,
        fallback: CGFloat,
        range: ClosedRange<CGFloat>
    ) -> CGFloat {
        guard UserDefaults.standard.object(forKey: key) != nil else { return fallback }
        let value = CGFloat(UserDefaults.standard.double(forKey: key))
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

private struct IslandPanelHostView: View {
    @ObservedObject var controller: IslandPanelController
    @ObservedObject var timer: CountdownTimerStore
    @ObservedObject var shelf: FileShelfStore
    @ObservedObject var camera: CameraStudioController
    @ObservedObject var eventKit: EventKitController
    @ObservedObject var clipboardHistory: ClipboardHistoryStore
    @ObservedObject var screenshotLibrary: ScreenshotLibraryStore
    let onHide: () -> Void
    @State private var isDropTargeted = false
    /// Owned here rather than by `IslandSurfaceView` so hover collapse, which
    /// swaps the surface out for the invisible trigger, keeps the media
    /// connection alive when the notch reopens.
    @StateObject private var music = MusicMediaController()

    var body: some View {
        ZStack(alignment: .top) {
            if controller.isCollapsed {
                Color.clear
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                    .background(
                        isDropTargeted ? Color.accentColor.opacity(0.20) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(
                                isDropTargeted ? Color.accentColor : Color.clear,
                                style: StrokeStyle(lineWidth: 2, dash: [5, 3])
                            )
                    }
                    .dropDestination(
                        for: URL.self,
                        action: { urls, _ in
                            let fileURLs = urls.filter(\.isFileURL)
                            guard !fileURLs.isEmpty else { return false }
                            shelf.add(urls: fileURLs)
                            controller.showFilesAfterDrop()
                            return true
                        },
                        isTargeted: { isDropTargeted = $0 }
                    )
                    .accessibilityLabel("Drop files here to add them to the XNotch shelf")
            } else {
                IslandSurfaceView(
                    panel: controller,
                    timer: timer,
                    shelf: shelf,
                    camera: camera,
                    eventKit: eventKit,
                    clipboardHistory: clipboardHistory,
                    screenshotLibrary: screenshotLibrary,
                    onHide: onHide,
                    music: music
                )
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)),
                        removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .top))
                    )
                )
            }
        }
        .frame(
            width: controller.panelContentWidth,
            height: controller.panelContentHeight,
            alignment: .top
        )
        .environment(\.colorScheme, .dark)
    }
}

final class FloatingIslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class MirrorPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private extension NSScreen {
    var xnotchDisplayUUID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let displayID = CGDirectDisplayID(number.uint32Value)
        guard let unmanaged = CGDisplayCreateUUIDFromDisplayID(displayID) else { return nil }
        let uuid = unmanaged.takeRetainedValue()
        return CFUUIDCreateString(nil, uuid) as String
    }

    var xnotchGeometry: NotchDisplayGeometry {
        NotchDisplayGeometry(
            frame: frame,
            visibleFrame: visibleFrame,
            safeAreaTop: safeAreaInsets.top,
            auxiliaryTopLeftArea: auxiliaryTopLeftArea,
            auxiliaryTopRightArea: auxiliaryTopRightArea
        )
    }
}
