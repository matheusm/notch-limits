import Foundation
import Testing
@testable import NotchLimits

@Suite("Notch panel navigation")
struct PanelNavigationTests {
    @Test(arguments: QuotaPanelSection.allCases)
    @MainActor func theNotchKeepsTheSelectedTabWhenItsDetailsAreRecreated(section: QuotaPanelSection) {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = Store(accounts: [], local: { _ in nil }, remote: { _ in Usage() }, autoRefresh: false)
        let model = NotchModel()
        let notch = NotchView(store: store, model: model, openSettings: {}, launchAtLogin: { false }, defaults: defaults)

        model.expanded = true
        #expect(notch.detail.selectedSection == nil)
        notch.detail.selectedSection = section

        model.expanded = false
        model.expanded = true
        #expect(notch.detail.selectedSection == section)
    }
}
