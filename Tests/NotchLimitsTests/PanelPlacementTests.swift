import Foundation
import Testing
@testable import NotchLimits

@Suite("Quota panel placement")
struct PanelPlacementTests {
    @Test @MainActor func theCollapsedWindowUsesOnlyTheHeaderBounds() {
        let model = NotchModel()
        let topCenter = CGPoint(x: 440, y: 900)
        let compact = model.windowFrame(topCenter: topCenter, accountCount: 3, mode: .rings, reservesExpandedSpace: false)
        let expanded = model.windowFrame(topCenter: topCenter, accountCount: 3, mode: .rings, reservesExpandedSpace: true)
        #expect(compact.width == model.collapsedWidth(accountCount: 3, mode: .rings))
        #expect(compact.height == model.headerHeight)
        #expect(expanded.height == model.panelHeight && expanded.width > compact.width)
        #expect(compact.midX == expanded.midX && compact.maxY == expanded.maxY)
    }

    @Test @MainActor func theFloatingHeadersKeepTheirOwnHeightDuringATransition() {
        let model = NotchModel()
        model.floating = true
        let compactHeight = model.headerHeight(expanded: false)
        let detailHeight = model.headerHeight(expanded: true)
        #expect(compactHeight > detailHeight)

        model.expanded = true
        #expect(model.headerHeight == detailHeight)
        #expect(model.headerHeight(expanded: false) == compactHeight)

        model.expanded = false
        #expect(model.headerHeight == compactHeight)
        #expect(model.headerHeight(expanded: true) == detailHeight)
    }

    private let primary = PanelScreen(
        frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050),
        notch: nil
    )
    private let notch = CGRect(x: -850, y: 868, width: 185, height: 32)

    @Test func hardwareNotchOnASecondaryDisplayTakesPriority() {
        let laptop = PanelScreen(frame: CGRect(x: -1512, y: 0, width: 1512, height: 900), visibleFrame: .zero, notch: notch)
        #expect(PanelPlacement.select(screens: [primary, laptop], showNotch: true, showFloating: true, menuBarHeight: 24)
            == .hardware(notch))
    }

    @Test func hardwareSelectionIsStableWhenSecondaryScreensReorder() {
        let left = PanelScreen(frame: .zero, visibleFrame: .zero, notch: notch)
        let right = PanelScreen(frame: .zero, visibleFrame: .zero, notch: notch.offsetBy(dx: 1920, dy: 0))
        #expect(PanelPlacement.select(screens: [primary, right, left], showNotch: true, showFloating: true, menuBarHeight: 24)
            == .hardware(notch))
    }

    @Test func safeAreaWithoutACameraGapIsIneligible() {
        let left = CGRect(x: 0, y: 1048, width: 960, height: 32)
        let right = CGRect(x: 960, y: 1048, width: 960, height: 32)
        #expect(PanelScreen.hardwareNotch(frame: primary.frame, safeTop: 32, left: left, right: nil) == nil)
        #expect(PanelScreen.hardwareNotch(frame: primary.frame, safeTop: 32, left: left, right: right) == nil)
    }

    @Test func disablingHardwareWithAnEligibleNotchUsesTheMenu() {
        let laptop = PanelScreen(frame: .zero, visibleFrame: .zero, notch: notch)
        #expect(PanelPlacement.select(screens: [primary, laptop], showNotch: false, showFloating: true, menuBarHeight: 24) == nil)
    }

    @Test func floatingIsOptInAndRequiresAScreen() {
        #expect(PanelPlacement.select(screens: [primary], showNotch: true, showFloating: false, menuBarHeight: 24) == nil)
        #expect(PanelPlacement.select(screens: [], showNotch: true, showFloating: true, menuBarHeight: 24) == nil)
    }

    @Test func floatingUsesThePrimaryScreenBelowItsMenuBar() {
        let secondary = PanelScreen(frame: CGRect(x: 1920, y: 200, width: 1920, height: 1080), visibleFrame: .zero, notch: nil)
        #expect(PanelPlacement.select(screens: [primary, secondary], showNotch: false, showFloating: true, menuBarHeight: 24)
            == .floating(CGPoint(x: 960, y: 1042)))
    }

    @Test func floatingReservesRoomForTheMenuBarWhenHidden() {
        let frame = CGRect(x: -1920, y: 200, width: 1920, height: 1080)
        let screen = PanelScreen(frame: frame, visibleFrame: frame, notch: nil)
        #expect(PanelPlacement.select(screens: [screen], showNotch: true, showFloating: true, menuBarHeight: 24)
            == .floating(CGPoint(x: -960, y: 1248)))
    }
}
