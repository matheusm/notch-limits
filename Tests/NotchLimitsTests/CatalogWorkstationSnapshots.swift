import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func workstationFavoritesInEveryQuotaPanel() throws {
        _ = workstationFixtures()
        let store = fixtureStore()
        try renderNotch(store, name: "workstation-notch", section: .tools)
        let menu = ContentView(store: store, launchAtLogin: false, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
        try Snapshot.render(menu, backdrop: false, appearance: nil, name: "workstation-menu")
        try Snapshot.render(window: QuotaPanel.makePanel(menu, maxHeight: 720), name: "workstation-keyboard")
    }

    @Test(arguments: [nil, .conversion, .emoji, .web, .tile, .color, .configure] as [WorkstationCommand?])
    func workstationPaletteWindows(page: WorkstationCommand?) throws {
        let app = workstationFixtures()
        let palette = WorkstationPalette(defaults: defaults, target: nil, applications: [app], page: page, trusted: { false })
        try Snapshot.render(window: WorkstationWindow.makeWindow(palette), name: "workstation-\(page?.rawValue ?? "palette")")
    }

    @Test func panelDisplayOptions() throws {
        defaults.set(PanelOpening.doubleClick.rawValue, forKey: PanelOpening.preferenceKey)
        defaults.set("fixture", forKey: PanelOpening.displayKey)
        let view = PanelControlsSettings(
            defaults: defaults,
            displays: { [.init(id: "fixture", name: "Fixture Display")] },
            showDisplayChoices: true
        )
        let controls = VStack(alignment: .leading, spacing: 8) {
            Tag("NOTCH PANEL")
            view
        }
        .frame(width: Theme.panelWidth - 40, alignment: .leading)
        .padding(20)
        .foregroundStyle(.white)
        .background(Theme.ground)
        try Snapshot.render(controls, backdrop: false, appearance: .darkAqua, name: "workstation-display-options")
    }

    @Test(arguments: [PanelOpening.click, .doubleClick])
    func clickOpeningPreservesTheCompactPill(opening: PanelOpening) throws {
        let model = NotchModel()
        model.opening = opening
        let view = NotchView(store: fixtureStore(), model: model, openSettings: {}, defaults: defaults)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 12)
        try Snapshot.render(view, backdrop: true, appearance: nil, name: "workstation-open-\(opening.rawValue)")
    }

    private func workstationFixtures() -> WorkstationAction {
        let app = WorkstationAction(id: "/Examples/Editor.app", kind: .app, title: "Editor", value: "/Examples/Editor.app")
        let snippet = WorkstationAction.custom(kind: .snippet, title: "Welcome", value: "Welcome!")!
        let home = WorkstationAction.custom(kind: .home, title: "Reading lights", value: "Reading lights")!
        var library = WorkstationLibrary()
        library.toggleFavorite(app)
        library.toggleFavorite(snippet)
        library.toggleFavorite(home)
        defaults.set(library.data, forKey: WorkstationLibrary.dataKey)
        defaults.set(true, forKey: WorkstationLibrary.enabledKey)
        return app
    }
}
