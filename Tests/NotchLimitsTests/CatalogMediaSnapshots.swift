import SwiftUI
import Testing
@testable import NotchLimits

extension Snapshots {
    @Test func nowPlayingInsideTheSharedPanelMaterials() throws {
        let deadline = ContinuousClock.now + .seconds(120)
        let sample = CatalogNowPlaying(
            id: UUID(),
            title: "A Long Walk Down the Harbor at the End of a Quiet Summer Evening",
            artist: "Harbor Sessions",
            validUntil: deadline
        )
        let noArtist = CatalogNowPlaying(id: sample.id, title: "A Quiet Morning", artist: nil, validUntil: deadline)
        try renderNowPlaying(sample, appearance: .liquidGlass, name: "now-playing-glass")
        try renderNowPlaying(noArtist, appearance: .classic, name: "now-playing-no-artist")
        try renderNowPlaying(sample, appearance: .liquidGlass, reduced: true, name: "now-playing-reduced")
        try renderNowPlaying(sample, appearance: .classic, controlsEnabled: false, name: "now-playing-busy")
        try renderNowPlaying(nil, appearance: .classic, name: "now-playing-absent")
    }

    @Test func manualPlaybackStatesAndRefresh() throws {
        let paused = CatalogTrack(title: "A Quiet Morning", subtitle: "Harbor Sessions", active: false, volume: 70)
        let states: [(String, CatalogMediaState)] = [
            ("paused", .playing(paused)),
            ("consent", .unavailable(.needsPermission)),
            ("error", .unavailable(.failed(-1712))),
        ]
        for (name, state) in states {
            let view = VStack(alignment: .leading, spacing: 8) {
                CatalogPlaybackView(player: CatalogMediaPlayer(state: state), source: .music, beforeOpening: {})
            }
            .padding(12)
            .frame(width: 380)
            .background(Theme.ground)
            .preferredColorScheme(.dark)
            try Snapshot.render(view, backdrop: false, appearance: nil, name: "catalog-media-\(name)")
        }
    }

    private func renderNowPlaying(
        _ sample: CatalogNowPlaying?,
        appearance: NotchAppearance,
        reduced: Bool = false,
        controlsEnabled: Bool = true,
        name: String
    ) throws {
        let shape = NotchSilhouette(compact: CGSize(width: 220, height: 32), expandedWidth: 290, floating: true, progress: 1)
        let view = VStack(alignment: .leading, spacing: 6) {
            CatalogNowPlayingView(snapshot: sample, controlsEnabled: controlsEnabled, perform: { _, _ in })
            Text(tr("Quotas", "Cotas", "Cuotas")).font(Theme.title)
        }
        .padding(14)
        .frame(width: 290, alignment: .leading)
        .background {
            NotchBackdrop(
                shape: shape,
                appearance: appearance.resolved(glassAvailable: NotchAppearance.glassAvailable, reduceTransparency: reduced)
            )
        }
        .transaction { $0.disablesAnimations = reduced }
        .preferredColorScheme(.dark)
        try Snapshot.render(view, backdrop: true, appearance: nil, name: name)
    }

    @Test func mediaInTheNotchAndMenuBar() throws {
        defaults.set(true, forKey: CatalogMediaSection.preferenceKey)
        let model = NotchModel()
        model.expanded = true
        let store = fixtureStore()
        let preview = CatalogMediaPreview(playback: .playing(CatalogMediaTests.song), output: catalogOutput)
        let notch = NotchView(store: store, model: model, openSettings: {}, launchAtLogin: { true }, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
            .environment(\.catalogMediaPreview, preview)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 28)
        try Snapshot.render(notch, backdrop: true, appearance: nil, name: "catalog-media-notch")
        model.floating = true
        try Snapshot.render(notch, backdrop: true, appearance: nil, name: "catalog-media-floating")
        let menu = ContentView(store: store, launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
            .environment(\.catalogMediaPreview, preview)
        try Snapshot.render(menu, backdrop: false, appearance: .aqua, name: "catalog-media-menu")
    }

    @Test func deniedMediaAndReadOnlySoundOutput() throws {
        defaults.set(true, forKey: CatalogMediaSection.preferenceKey)
        let hardware = CatalogOutputState(devices: [.init(id: 3, name: "HDMI Display")], selected: 3)
        let preview = CatalogMediaPreview(playback: .unavailable(.denied), output: hardware)
        let menu = ContentView(store: fixtureStore(), launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
            .environment(\.catalogMediaPreview, preview)
        try Snapshot.render(menu, backdrop: false, appearance: nil, name: "catalog-media-denied")
    }

    @Test func mediaSettingsEntry() throws {
        defaults.set(true, forKey: CatalogMediaSection.preferenceKey)
        let home = settingsHome()
        let settings = AccountSettings(file: home.file, home: home.dir.path) { _ in }
        settings.reload()
        let view = SettingsView(
            model: settings,
            notifications: notifications(on: false),
            maxHeight: 1_500,
            defaults: defaults,
            initialSection: .tools
        )
        try Snapshot.render(window: SettingsWindow.makeWindow(view), name: "catalog-media-settings")
    }

    @Test func localAudioWithTimedLyrics() throws {
        defaults.set(true, forKey: CatalogMediaSection.preferenceKey)
        defaults.set(CatalogMediaSource.local.rawValue, forKey: CatalogMediaSection.sourceKey)
        let dir = TempDir()
        let audio = try CatalogMediaTests.localAudio(in: dir)
        audio.setSpeed(1.25)
        let preview = CatalogMediaPreview(playback: .loading, output: catalogOutput, localAudio: audio)
        let menu = ContentView(store: fixtureStore(), launchAtLogin: true, defaults: defaults)
            .environment(\.initialQuotaPanelSection, .tools)
            .environment(\.catalogMediaPreview, preview)
        try Snapshot.render(menu, backdrop: false, appearance: nil, name: "catalog-media-local")
    }

    private var catalogOutput: CatalogOutputState {
        CatalogOutputState(
            devices: [.init(id: 1, name: "MacBook Speakers"), .init(id: 2, name: "USB Headphones")],
            selected: 1,
            canSelect: true,
            volume: 0.45,
            canAdjustVolume: true,
            muted: false,
            canMute: true
        )
    }
}
