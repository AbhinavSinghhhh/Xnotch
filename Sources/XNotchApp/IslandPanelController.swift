import AppKit
import QuartzCore
import SwiftUI
import XNotchCore

@MainActor
final class IslandPanelController: NSObject, ObservableObject {
    @Published private(set) var isVisible = false
    @Published private(set) var isExpanded = true
    @Published private(set) var isDashboardOpen = false
    @Published private(set) var hasPendingDroppedFiles = false
    @Published private(set) var revealOnHover: Bool
    @Published private(set) var surfaceWidth: CGFloat
    @Published private(set) var surfaceHeight: CGFloat
    let clipboardHistory = ClipboardHistoryStore()
    let screenshotLibrary = ScreenshotLibraryStore()

    var panelContentHeight: CGFloat {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return surfaceHeight }
        return isDashboardOpen
            ? min(max(surfaceHeight, 390), screen.visibleFrame.height - 24)
            : surfaceHeight
    }

    var panelContentWidth: CGFloat {
        if revealOnHover && !isExpanded {
            return surfaceWidth
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return surfaceWidth }
        let availableWidth = revealOnHover ? screen.frame.width : screen.visibleFrame.width - 24
        return min(surfaceWidth, max(availableWidth, 1))
    }

    private var panel: FloatingIslandPanel?
    private var mirrorPreviewPanel: MirrorPreviewPanel?
    private var collapseWorkItem: DispatchWorkItem?
    private var didApplyStartupSettings = false

    private let defaultWidth: CGFloat = 360
    private let defaultHeight: CGFloat = 78
    private let triggerHeight: CGFloat = 16

    override init() {
        revealOnHover = UserDefaults.standard.bool(forKey: "surface.revealOnHover")
        surfaceWidth = Self.setting("surface.width", fallback: 360, range: 240...600)
        surfaceHeight = Self.setting("surface.height", fallback: 78, range: 48...160)
        super.init()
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

    func prepareForLaunch(
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        guard !didApplyStartupSettings else { return }
        didApplyStartupSettings = true
        if revealOnHover {
            show(timer: timer, shelf: shelf, camera: camera, eventKit: eventKit)
        }
    }

    func toggle(
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        isVisible ? hide() : show(timer: timer, shelf: shelf, camera: camera, eventKit: eventKit)
    }

    func show(
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        refreshSettings()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        if let panel {
            isDashboardOpen = true
            isExpanded = !revealOnHover
            reposition(panel, on: screen)
            panel.orderFrontRegardless()
            isVisible = true
            return
        }

        isDashboardOpen = true
        isExpanded = !revealOnHover
        let frame = frame(for: screen)
        let panel = FloatingIslandPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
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
        panel.orderFrontRegardless()
        isVisible = true
    }

    func hide() {
        collapseWorkItem?.cancel()
        panel?.orderOut(nil)
        closeMirrorPreview()
        hasPendingDroppedFiles = false
        isVisible = false
        isExpanded = false
        isDashboardOpen = false
    }

    func toggleDashboard() {
        isDashboardOpen.toggle()
        resizePanel(animated: true)
    }

    func showFilesAfterDrop() {
        hasPendingDroppedFiles = true
        isDashboardOpen = true
        isExpanded = true
        collapseWorkItem?.cancel()
        resizePanel(animated: true)
    }

    func consumeDroppedFilesRequest() {
        hasPendingDroppedFiles = false
    }

    func openMirrorPreview(camera: CameraStudioController) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        if let mirrorPreviewPanel {
            mirrorPreviewPanel.orderFrontRegardless()
            return
        }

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
        previewPanel.orderFrontRegardless()
    }

    func closeMirrorPreview() {
        guard mirrorPreviewPanel != nil else { return }
        mirrorPreviewPanel?.orderOut(nil)
        mirrorPreviewPanel = nil
        if revealOnHover, isVisible, let panel,
           !panel.frame.contains(NSEvent.mouseLocation) {
            pointerHoverChanged(false)
        }
    }

    func setRevealOnHover(
        _ enabled: Bool,
        timer: CountdownTimerStore,
        shelf: FileShelfStore,
        camera: CameraStudioController,
        eventKit: EventKitController
    ) {
        revealOnHover = enabled
        UserDefaults.standard.set(enabled, forKey: "surface.revealOnHover")
        if enabled {
            show(timer: timer, shelf: shelf, camera: camera, eventKit: eventKit)
        } else if isVisible {
            collapseWorkItem?.cancel()
            isDashboardOpen = false
            isExpanded = true
            resizePanel(animated: false)
        }
    }

    func updateSurfaceSize(width: Double, height: Double) {
        surfaceWidth = min(max(CGFloat(width), 240), 600)
        surfaceHeight = min(max(CGFloat(height), 48), 160)
        UserDefaults.standard.set(Double(surfaceWidth), forKey: "surface.width")
        UserDefaults.standard.set(Double(surfaceHeight), forKey: "surface.height")
        if isVisible { resizePanel(animated: false) }
    }

    func pointerHoverChanged(_ isHovering: Bool) {
        guard revealOnHover, isVisible else { return }
        collapseWorkItem?.cancel()
        if isHovering {
            isDashboardOpen = true
            if UserDefaults.standard.bool(forKey: "surface.reducedMotion") {
                isExpanded = true
            } else {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                    isExpanded = true
                }
            }
            resizePanel(animated: true)
        } else {
            let workItem = DispatchWorkItem { [weak self] in
                guard let self, self.revealOnHover, self.isVisible else { return }
                guard self.mirrorPreviewPanel == nil else { return }
                self.isDashboardOpen = false
                if UserDefaults.standard.bool(forKey: "surface.reducedMotion") {
                    self.isExpanded = false
                } else {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                        self.isExpanded = false
                    }
                }
                self.resizePanel(animated: true)
            }
            collapseWorkItem = workItem
            let delay = Self.setting("surface.hoverDismissDelay", fallback: 3, range: 1...10)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
        }
    }

    @objc private func displayParametersChanged() {
        guard isVisible, let screen = NSScreen.main ?? NSScreen.screens.first, let panel else { return }
        reposition(panel, on: screen)
    }

    private func refreshSettings() {
        revealOnHover = UserDefaults.standard.bool(forKey: "surface.revealOnHover")
        surfaceWidth = Self.setting("surface.width", fallback: defaultWidth, range: 240...600)
        surfaceHeight = Self.setting("surface.height", fallback: defaultHeight, range: 48...160)
    }

    private func frame(for screen: NSScreen) -> CGRect {
        if revealOnHover {
            if isExpanded {
                return FloatingSurfaceGeometry.topCenterFrame(
                    in: screen.frame,
                    width: surfaceWidth,
                    height: panelContentHeight
                )
            }
            return FloatingSurfaceGeometry.hoverTriggerFrame(
                in: screen.frame,
                width: surfaceWidth,
                height: triggerHeight
            )
        }
        return FloatingSurfaceGeometry.frame(
            in: screen.visibleFrame,
            width: surfaceWidth,
            height: panelContentHeight
        )
    }

    private func reposition(_ panel: NSPanel, on screen: NSScreen) {
        panel.setFrame(frame(for: screen), display: false)
    }

    private func resizePanel(animated: Bool) {
        guard let panel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let newFrame = frame(for: screen)
        let reducedMotion = UserDefaults.standard.bool(forKey: "surface.reducedMotion")
        guard animated, !reducedMotion else {
            panel.setFrame(newFrame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.38
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.24, 1.0)
            panel.animator().setFrame(newFrame, display: true)
        }
    }

    private static func setting(
        _ key: String,
        fallback: CGFloat,
        range: ClosedRange<CGFloat>
    ) -> CGFloat {
        guard UserDefaults.standard.object(forKey: key) != nil else { return fallback }
        return min(max(CGFloat(UserDefaults.standard.double(forKey: key)), range.lowerBound), range.upperBound)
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

    var body: some View {
        Group {
            if controller.revealOnHover && !controller.isExpanded {
                Color.clear
                    .contentShape(Rectangle())
                    .background(
                        isDropTargeted ? Color.accentColor.opacity(0.18) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(
                                isDropTargeted ? Color.accentColor : Color.clear,
                                style: StrokeStyle(lineWidth: 2, dash: [5, 3])
                            )
                    }
                    .onHover { controller.pointerHoverChanged($0) }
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
                    onHide: onHide
                )
                    .onHover { controller.pointerHoverChanged($0) }
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 0.82, anchor: .top).combined(with: .opacity),
                            removal: .scale(scale: 0.82, anchor: .top).combined(with: .opacity)
                        )
                    )
            }
        }
        .frame(
            width: controller.panelContentWidth,
            height: controller.revealOnHover && !controller.isExpanded
                ? 16
                : controller.panelContentHeight
        )
    }
}

private final class FloatingIslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class MirrorPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
