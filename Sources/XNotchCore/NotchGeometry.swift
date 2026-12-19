import CoreGraphics
import Foundation

/// The three resting states of the floating island.
public enum IslandPresentation: String, Sendable {
    /// Hover mode is armed, but the pointer is elsewhere. Only an invisible trigger remains.
    case collapsed
    /// A compact bar without dashboard pages.
    case compact
    /// The full control centre with page picker and scrollable content.
    case dashboard
}

/// Geometry reported by an `NSScreen`, normalised for layout tests.
public struct NotchDisplayGeometry: Equatable, Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let safeAreaTop: CGFloat
    public let auxiliaryTopLeftArea: CGRect?
    public let auxiliaryTopRightArea: CGRect?

    public init(
        frame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat = 0,
        auxiliaryTopLeftArea: CGRect? = nil,
        auxiliaryTopRightArea: CGRect? = nil
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = auxiliaryTopRightArea
    }

    /// The physical camera housing in screen coordinates, when the display has one.
    ///
    /// macOS exposes the two menu-bar areas to the left and right of the housing.
    /// The gap between them is the housing; on displays without a notch those areas
    /// are absent or touch, so this returns `nil`.
    public var notchRect: CGRect? {
        guard safeAreaTop > 1,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else {
            return nil
        }
        let minX = max(left.maxX, frame.minX)
        let maxX = min(right.minX, frame.maxX)
        let width = maxX - minX
        let height = min(max(safeAreaTop, 1), frame.height)
        guard width >= 40, left.midX < right.midX else { return nil }
        return CGRect(x: minX, y: frame.maxY - height, width: width, height: height)
    }

    public var hasPhysicalNotch: Bool { notchRect != nil }

    /// Menu-bar height, whether or not the display has a notch.
    public var menuBarHeight: CGFloat {
        max(0, frame.maxY - visibleFrame.maxY)
    }
}

/// Resolved frames and view traits for one presentation state.
public struct IslandLayout: Equatable, Sendable {
    public let presentation: IslandPresentation
    /// Screen-coordinate frame for the panel.
    public let panelFrame: CGRect
    /// Screen-coordinate region that reveals the island while it is collapsed.
    public let hotZone: CGRect
    /// Whether the surface is flush with the top edge and wraps the hardware notch.
    public let attachedToTopEdge: Bool
    /// Height reserved inside the surface for the notch and menu-bar wings.
    public let topEdgeInset: CGFloat
    /// Width of the physical housing; zero on displays without one.
    public let notchWidth: CGFloat

    /// Width available on either side of the housing for compact wing controls.
    public var wingWidth: CGFloat {
        guard attachedToTopEdge, presentation != .collapsed else { return 0 }
        return max(0, (panelFrame.width - notchWidth) / 2)
    }

    /// Wing controls are only drawn when both sides have usable room.
    public var usesWingChrome: Bool {
        wingWidth >= NotchIslandGeometry.minimumWingWidth
    }
}

public enum NotchIslandGeometry {
    /// Minimum content height below the housing for the compact header.
    public static let compactContentHeight: CGFloat = 44
    /// Minimum wing width before the header moves all controls below the housing.
    /// The right wing holds two 26 pt controls, 2 pt spacing, and 6 pt trailing padding.
    public static let minimumWingWidth: CGFloat = 62
    public static let defaultDashboardHeight: CGFloat = 408

    /// Expands a requested compact height so it can hold the housing plus a usable header.
    public static func effectiveCompactHeight(
        requested: CGFloat,
        for display: NotchDisplayGeometry
    ) -> CGFloat {
        let requested = finite(requested, fallback: 78)
        guard let notch = display.notchRect else { return max(1, requested) }
        return max(requested, notch.height + compactContentHeight)
    }

    /// Total height for the dashboard, including the notch band when present.
    public static func dashboardHeight(
        for display: NotchDisplayGeometry,
        base: CGFloat = defaultDashboardHeight
    ) -> CGFloat {
        let base = max(300, finite(base, fallback: defaultDashboardHeight))
        let notchHeight = display.notchRect?.height ?? 0
        let desired = base + notchHeight
        let available = max(220, display.visibleFrame.height - 16)
        return min(desired, available)
    }

    public static func layout(
        for display: NotchDisplayGeometry,
        presentation: IslandPresentation,
        width: CGFloat,
        compactHeight: CGFloat,
        dashboardHeight: CGFloat,
        floatingTopInset: CGFloat = 8,
        horizontalInset: CGFloat = 12,
        hotZonePadding: CGFloat = 16
    ) -> IslandLayout {
        let screen = display.frame
        let safeWidth = max(1, finite(width, fallback: 360))
        let compact = effectiveCompactHeight(requested: compactHeight, for: display)
        let dashboard = max(finite(dashboardHeight, fallback: defaultDashboardHeight), compact)
        let notch = display.notchRect

        let hotZone: CGRect
        if let notch {
            // Stay inside the menu-bar band so the collapsed trigger never
            // intercepts clicks in windows below the notch.
            let hotWidth = min(max(notch.width + max(0, hotZonePadding) * 2, 1), max(screen.width, 1))
            let hotHeight = min(max(notch.height, 1), max(screen.height, 1))
            hotZone = CGRect(
                x: clampedOrigin(center: notch.midX, length: hotWidth, lower: screen.minX, upper: screen.maxX),
                y: screen.maxY - hotHeight,
                width: hotWidth,
                height: hotHeight
            )
        } else {
            let hotWidth = min(max(safeWidth, 220), max(screen.width, 1))
            let hotHeight = min(18, max(screen.height, 1))
            hotZone = CGRect(
                x: clampedOrigin(center: screen.midX, length: hotWidth, lower: screen.minX, upper: screen.maxX),
                y: screen.maxY - hotHeight,
                width: hotWidth,
                height: hotHeight
            )
        }

        guard presentation != .collapsed else {
            return IslandLayout(
                presentation: .collapsed,
                panelFrame: hotZone,
                hotZone: hotZone,
                attachedToTopEdge: notch != nil,
                topEdgeInset: notch?.height ?? 0,
                notchWidth: notch?.width ?? 0
            )
        }

        if let notch {
            let panelWidth = min(max(safeWidth, notch.width), max(screen.width, 1))
            let panelHeight = min(presentation == .dashboard ? dashboard : compact, max(screen.height, 1))
            let frame = CGRect(
                x: clampedOrigin(center: notch.midX, length: panelWidth, lower: screen.minX, upper: screen.maxX),
                y: screen.maxY - panelHeight,
                width: panelWidth,
                height: panelHeight
            )
            return IslandLayout(
                presentation: presentation,
                panelFrame: frame,
                hotZone: hotZone,
                attachedToTopEdge: true,
                topEdgeInset: notch.height,
                notchWidth: notch.width
            )
        }

        let visible = display.visibleFrame
        let maximumWidth = max(1, visible.width - 2 * max(0, horizontalInset))
        let panelWidth = min(safeWidth, maximumWidth)
        let requestedHeight = presentation == .dashboard ? dashboard : compact
        let maximumHeight = max(1, visible.height - max(0, floatingTopInset))
        let panelHeight = min(max(1, requestedHeight), maximumHeight)
        let y = max(visible.minY, visible.maxY - max(0, floatingTopInset) - panelHeight)
        let frame = CGRect(
            x: visible.midX - panelWidth / 2,
            y: y,
            width: panelWidth,
            height: panelHeight
        )
        return IslandLayout(
            presentation: presentation,
            panelFrame: frame,
            hotZone: hotZone,
            attachedToTopEdge: false,
            topEdgeInset: 0,
            notchWidth: 0
        )
    }

    private static func clampedOrigin(
        center: CGFloat,
        length: CGFloat,
        lower: CGFloat,
        upper: CGFloat
    ) -> CGFloat {
        let maximumOrigin = max(lower, upper - length)
        return min(max(center - length / 2, lower), maximumOrigin)
    }

    private static func finite(_ value: CGFloat, fallback: CGFloat) -> CGFloat {
        value.isFinite ? value : fallback
    }
}
