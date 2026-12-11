import Foundation
import Testing
@testable import NotchLimits

@Suite("Panel controls")
struct CatalogPanelControlsTests {
    @Test func tabDraggingTracksThePointerAndOnlySelectsAnInBoundsDestination() {
        let track = SectionTrack(width: 320, count: 4)
        #expect(track.lensCenter(at: 5) == 40)
        #expect(track.lensCenter(at: 130) == 130)
        #expect(track.lensCenter(at: 320) == 280)
        #expect(track.index(at: 130, rightToLeft: false) == 1)
        #expect(track.index(at: 130, rightToLeft: true) == 2)
        #expect(track.index(at: 320, rightToLeft: false) == 3)
        #expect(track.index(at: -1, rightToLeft: false) == nil)
        #expect(track.index(at: 321, rightToLeft: false) == nil)
        #expect(SectionTrack(width: 0, count: 4).index(at: 0, rightToLeft: false) == nil)
    }

    @Test func notchAppearanceRespectsTheSavedChoiceAndTransparencyAvailability() {
        #expect(NotchAppearance.defaultChoice == .liquidGlass)
        #expect(NotchAppearance.liquidGlass.resolved(glassAvailable: true, reduceTransparency: false) == .liquidGlass)
        #expect(NotchAppearance.liquidGlass.resolved(glassAvailable: true, reduceTransparency: true) == .classic)
        #expect(NotchAppearance.liquidGlass.resolved(glassAvailable: false, reduceTransparency: false) == .classic)
        #expect(NotchAppearance.classic.resolved(glassAvailable: true, reduceTransparency: false) == .classic)
    }

    @Test func clickModeIgnoresHoverAndClosesAfterLeaving() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var state = HoverState()
        state.update(inside: true, now: start, clickOnly: true)
        state.update(inside: true, now: start + 2, clickOnly: true)
        #expect(!state.expanded)
        state.click()
        #expect(state.expanded)
        state.update(inside: false, now: start + 3, clickOnly: true)
        state.update(inside: false, now: start + 4, clickOnly: true)
        #expect(!state.expanded)
        state.update(inside: true, now: start + 5, clickOnly: true)
        state.click()
        state.click()
        #expect(!state.expanded)
    }

    @Test func preferredDisplayCanFloatAlongsideAHardwareNotch() {
        let notch = CGRect(x: 600, y: 868, width: 185, height: 32)
        let laptop = PanelScreen(frame: .zero, visibleFrame: .zero, notch: notch, id: "laptop")
        let frame = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let monitor = PanelScreen(frame: frame, visibleFrame: frame, notch: nil, id: "monitor")
        let screens = [laptop, monitor]
        #expect(PanelPlacement.select(
            screens: screens, showNotch: true, showFloating: true, menuBarHeight: 24, preferredID: "monitor"
        ) == .floating(CGPoint(x: -960, y: 1048)))
        #expect(PanelPlacement.select(
            screens: screens, showNotch: true, showFloating: false, menuBarHeight: 24, preferredID: "monitor"
        ) == nil)
        #expect(PanelPlacement.select(
            screens: screens, showNotch: true, showFloating: true, menuBarHeight: 24, preferredID: "disconnected"
        ) == .hardware(notch))
    }

    @Test func clickOpeningWaitsForThePointerToLeaveAfterAnExternalWindowOpens() {
        var state = HoverState()
        state.click()
        state.dismiss()
        state.click()
        #expect(!state.expanded)
        state.update(inside: false, now: Date(timeIntervalSince1970: 1_800_000_000), clickOnly: true)
        state.click()
        #expect(state.expanded)
    }
}
