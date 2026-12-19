import CoreGraphics
import XCTest
@testable import XNotchCore

final class NotchGeometryTests: XCTestCase {
    private let notchedDisplay = NotchDisplayGeometry(
        frame: CGRect(x: 0, y: 0, width: 1710, height: 1107),
        visibleFrame: CGRect(x: 0, y: 0, width: 1710, height: 1073.5),
        safeAreaTop: 33.5,
        auxiliaryTopLeftArea: CGRect(x: 0, y: 1073.5, width: 762.5, height: 33.5),
        auxiliaryTopRightArea: CGRect(x: 947.5, y: 1073.5, width: 762.5, height: 33.5)
    )

    private let externalDisplay = NotchDisplayGeometry(
        frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1415)
    )

    func testPhysicalNotchIsDerivedFromAuxiliaryMenuBarAreas() throws {
        let notch = try XCTUnwrap(notchedDisplay.notchRect)
        XCTAssertEqual(notch.origin.x, 762.5, accuracy: 0.001)
        XCTAssertEqual(notch.origin.y, 1073.5, accuracy: 0.001)
        XCTAssertEqual(notch.width, 185, accuracy: 0.001)
        XCTAssertEqual(notch.height, 33.5, accuracy: 0.001)
        XCTAssertTrue(notchedDisplay.hasPhysicalNotch)
        XCTAssertEqual(notchedDisplay.menuBarHeight, 33.5, accuracy: 0.001)
    }

    func testDisplaysWithoutHousingHaveNoNotch() {
        XCTAssertNil(externalDisplay.notchRect)
        XCTAssertFalse(externalDisplay.hasPhysicalNotch)
        XCTAssertEqual(externalDisplay.menuBarHeight, 25, accuracy: 0.001)

        let touchingAreas = NotchDisplayGeometry(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
            safeAreaTop: 25,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 875, width: 720, height: 25),
            auxiliaryTopRightArea: CGRect(x: 720, y: 875, width: 720, height: 25)
        )
        XCTAssertNil(touchingAreas.notchRect)
    }

    func testPhysicalNotchUsesScreenCoordinatesOnOffsetDisplays() throws {
        let leftDisplay = NotchDisplayGeometry(
            frame: CGRect(x: -1710, y: 0, width: 1710, height: 1107),
            visibleFrame: CGRect(x: -1710, y: 0, width: 1710, height: 1073.5),
            safeAreaTop: 33.5,
            auxiliaryTopLeftArea: CGRect(x: -1710, y: 1073.5, width: 762.5, height: 33.5),
            auxiliaryTopRightArea: CGRect(x: -762.5, y: 1073.5, width: 762.5, height: 33.5)
        )
        let notch = try XCTUnwrap(leftDisplay.notchRect)
        XCTAssertEqual(notch.origin.x, -947.5, accuracy: 0.001)
        XCTAssertEqual(notch.origin.y, 1073.5, accuracy: 0.001)
        XCTAssertEqual(notch.width, 185, accuracy: 0.001)

        let layout = NotchIslandGeometry.layout(
            for: leftDisplay,
            presentation: .dashboard,
            width: 420,
            compactHeight: 78,
            dashboardHeight: NotchIslandGeometry.dashboardHeight(for: leftDisplay)
        )
        XCTAssertEqual(layout.panelFrame.midX, -855, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.maxY, 1107, accuracy: 0.001)
        XCTAssertEqual(layout.hotZone.midX, -855, accuracy: 0.001)
    }

    func testNotchLayoutWrapsHousingAndFillsWings() {
        let layout = NotchIslandGeometry.layout(
            for: notchedDisplay,
            presentation: .dashboard,
            width: 420,
            compactHeight: 100,
            dashboardHeight: NotchIslandGeometry.dashboardHeight(for: notchedDisplay)
        )

        XCTAssertTrue(layout.attachedToTopEdge)
        XCTAssertEqual(layout.topEdgeInset, 33.5, accuracy: 0.001)
        XCTAssertEqual(layout.notchWidth, 185, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.width, 420, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.maxY, 1107, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.midX, 855, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.height, 441.5, accuracy: 0.001)
        XCTAssertEqual(layout.wingWidth, 117.5, accuracy: 0.001)
        XCTAssertTrue(layout.usesWingChrome)
    }

    func testCompactHeightExpandsToFitHousingAndHeader() {
        let layout = NotchIslandGeometry.layout(
            for: notchedDisplay,
            presentation: .compact,
            width: 360,
            compactHeight: 48,
            dashboardHeight: 500
        )

        XCTAssertEqual(layout.panelFrame.height, 77.5, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.maxY, 1107, accuracy: 0.001)
        XCTAssertEqual(layout.wingWidth, 87.5, accuracy: 0.001)
        XCTAssertTrue(layout.usesWingChrome)
    }

    func testNarrowNotchSurfaceFallsBackToHeaderBelowTheHousing() {
        let layout = NotchIslandGeometry.layout(
            for: notchedDisplay,
            presentation: .compact,
            width: 240,
            compactHeight: 78,
            dashboardHeight: 441.5
        )

        XCTAssertEqual(layout.panelFrame.width, 240, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.midX, 855, accuracy: 0.001)
        XCTAssertEqual(layout.wingWidth, 27.5, accuracy: 0.001)
        XCTAssertFalse(layout.usesWingChrome)
    }

    func testWingChromeAppearsOnlyWhenBothSidesFitTheirControls() {
        let justTooNarrow = NotchIslandGeometry.layout(
            for: notchedDisplay,
            presentation: .compact,
            width: 300,
            compactHeight: 78,
            dashboardHeight: 441.5
        )
        XCTAssertEqual(justTooNarrow.wingWidth, 57.5, accuracy: 0.001)
        XCTAssertFalse(justTooNarrow.usesWingChrome)

        let fitting = NotchIslandGeometry.layout(
            for: notchedDisplay,
            presentation: .compact,
            width: 310,
            compactHeight: 78,
            dashboardHeight: 441.5
        )
        XCTAssertEqual(fitting.wingWidth, 62.5, accuracy: 0.001)
        XCTAssertTrue(fitting.usesWingChrome)
    }

    func testPanelNeverNarrowsBelowThePhysicalHousing() {
        let layout = NotchIslandGeometry.layout(
            for: notchedDisplay,
            presentation: .compact,
            width: 80,
            compactHeight: 78,
            dashboardHeight: 441.5
        )

        XCTAssertGreaterThanOrEqual(layout.panelFrame.width, 185)
        XCTAssertEqual(layout.panelFrame.midX, 855, accuracy: 0.001)
    }

    func testCollapsedNotchLayoutBecomesAnInvisibleTriggerAroundTheHousing() {
        let layout = NotchIslandGeometry.layout(
            for: notchedDisplay,
            presentation: .collapsed,
            width: 420,
            compactHeight: 78,
            dashboardHeight: 441.5
        )

        XCTAssertEqual(layout.panelFrame, layout.hotZone)
        XCTAssertEqual(layout.hotZone.width, 217, accuracy: 0.001)
        XCTAssertEqual(layout.hotZone.height, 33.5, accuracy: 0.001)
        XCTAssertEqual(layout.hotZone.midX, 855, accuracy: 0.001)
        XCTAssertEqual(layout.hotZone.maxY, 1107, accuracy: 0.001)
        XCTAssertEqual(layout.hotZone.minY, 1073.5, accuracy: 0.001)
        XCTAssertFalse(layout.usesWingChrome)
    }

    func testExternalDisplayPositionsCompactIslandBelowTheMenuBar() {
        let layout = NotchIslandGeometry.layout(
            for: externalDisplay,
            presentation: .compact,
            width: 360,
            compactHeight: 78,
            dashboardHeight: 408
        )

        XCTAssertFalse(layout.attachedToTopEdge)
        XCTAssertEqual(layout.topEdgeInset, 0)
        XCTAssertEqual(layout.notchWidth, 0)
        XCTAssertEqual(layout.panelFrame.midX, 1280, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.maxY, 1407, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame.height, 78, accuracy: 0.001)
        XCTAssertEqual(layout.wingWidth, 0)
        XCTAssertFalse(layout.usesWingChrome)
    }

    func testExternalDisplayHotZoneIsTopCenterAndFollowsRequestedWidth() {
        let layout = NotchIslandGeometry.layout(
            for: externalDisplay,
            presentation: .collapsed,
            width: 320,
            compactHeight: 78,
            dashboardHeight: 408
        )

        XCTAssertEqual(layout.hotZone.width, 320, accuracy: 0.001)
        XCTAssertEqual(layout.hotZone.height, 18, accuracy: 0.001)
        XCTAssertEqual(layout.hotZone.midX, 1280, accuracy: 0.001)
        XCTAssertEqual(layout.hotZone.maxY, 1440, accuracy: 0.001)
        XCTAssertEqual(layout.panelFrame, layout.hotZone)
    }

    func testDashboardStaysInsideNarrowDisplays() {
        let smallDisplay = NotchDisplayGeometry(
            frame: CGRect(x: 0, y: 0, width: 800, height: 500),
            visibleFrame: CGRect(x: 0, y: 0, width: 800, height: 475)
        )
        let dashboard = NotchIslandGeometry.dashboardHeight(for: smallDisplay)
        let layout = NotchIslandGeometry.layout(
            for: smallDisplay,
            presentation: .dashboard,
            width: 1000,
            compactHeight: 78,
            dashboardHeight: dashboard
        )

        XCTAssertLessThanOrEqual(layout.panelFrame.width, 776)
        XCTAssertLessThanOrEqual(layout.panelFrame.height, 459)
        XCTAssertLessThanOrEqual(layout.panelFrame.maxY, 475)
        XCTAssertGreaterThanOrEqual(layout.panelFrame.minY, 0)
    }

    func testLayoutClampsInvalidInput() {
        let layout = NotchIslandGeometry.layout(
            for: externalDisplay,
            presentation: .dashboard,
            width: .nan,
            compactHeight: .infinity,
            dashboardHeight: -.infinity
        )

        XCTAssertTrue(layout.panelFrame.width.isFinite)
        XCTAssertTrue(layout.panelFrame.height.isFinite)
        XCTAssertGreaterThan(layout.panelFrame.width, 0)
        XCTAssertGreaterThan(layout.panelFrame.height, 0)
    }
}
