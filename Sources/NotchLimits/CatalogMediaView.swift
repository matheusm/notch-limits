import SwiftUI

struct CatalogMediaPreview {
    let playback: CatalogMediaState
    let output: CatalogOutputState
    var localAudio: CatalogLocalAudio?
}

private enum CatalogMediaPreviewKey: EnvironmentKey {
    static let defaultValue: CatalogMediaPreview? = nil
}

extension EnvironmentValues {
    var catalogMediaPreview: CatalogMediaPreview? {
        get { self[CatalogMediaPreviewKey.self] }
        set { self[CatalogMediaPreviewKey.self] = newValue }
    }
}

@MainActor
struct CatalogMediaSection: View {
    static let preferenceKey = "showCatalogMedia"
    static let sourceKey = "catalogMediaSource"
    @AppStorage private var enabled: Bool
    @AppStorage private var source: CatalogMediaSource
    @Environment(\.catalogMediaPreview) private var preview
    private let player: CatalogMediaPlayer
    private let beforeOpening: () -> Void

    init(defaults: UserDefaults, player: CatalogMediaPlayer, beforeOpening: @escaping () -> Void) {
        _enabled = AppStorage(wrappedValue: false, Self.preferenceKey, store: defaults)
        _source = AppStorage(wrappedValue: .music, Self.sourceKey, store: defaults)
        self.player = player
        self.beforeOpening = beforeOpening
    }

    var body: some View {
        if enabled {
            Separator()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Tag(tr("Media and audio", "Mídia e áudio", "Medios y audio"))
                    Spacer()
                    sourcePicker
                }
                if source == .local {
                    CatalogLocalAudioView(audio: preview?.localAudio, beforeOpening: collapsePanel, enabled: { enabled })
                } else if preview == nil {
                    CatalogPlaybackView(player: player, source: source, beforeOpening: collapsePanel)
                } else {
                    CatalogPreviewPlayback(source: source, beforeOpening: collapsePanel, playback: preview?.playback ?? .loading)
                        .id(source)
                }
                Separator()
                CatalogOutputView(preview: preview?.output, beforePermission: collapsePanel)
            }
            .padding(.vertical, 10)
        }
    }

    private var sourcePicker: some View {
        let label = tr("Playback source", "Fonte de reprodução", "Fuente de reproducción")
        return Menu {
            Picker(label, selection: $source) {
                ForEach(CatalogMediaSource.allCases, id: \.self) { option in
                    Text(option.name).tag(option)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(source.name)
                Image(systemName: "chevron.down").font(Theme.label).accessibilityHidden(true)
            }
            .font(Theme.control)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Theme.fill, in: Capsule())
        }
        .catalogMediaMenu(label)
        .accessibilityValue(source.name)
    }

    private func collapsePanel() {
        beforeOpening()
        QuotaPanel.shared.dismiss()
    }
}

@MainActor
private struct CatalogPreviewPlayback: View {
    @StateObject private var player: CatalogMediaPlayer
    let source: CatalogMediaSource
    let beforeOpening: () -> Void

    init(source: CatalogMediaSource, beforeOpening: @escaping () -> Void, playback: CatalogMediaState) {
        self.source = source
        self.beforeOpening = beforeOpening
        _player = StateObject(wrappedValue: CatalogMediaPlayer(state: playback))
    }

    var body: some View {
        CatalogPlaybackView(player: player, source: source, beforeOpening: beforeOpening)
    }
}

@MainActor
struct CatalogMediaSettings: View {
    @AppStorage private var enabled: Bool

    init(defaults: UserDefaults) {
        _enabled = AppStorage(wrappedValue: false, CatalogMediaSection.preferenceKey, store: defaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Media and audio", "Mídia e áudio", "Medios y audio"))
            SettingsSwitch(title: tr(
                "Show playback and sound controls",
                "Mostrar controles de reprodução e som",
                "Mostrar controles de reproducción y sonido"
            ), isOn: enabled) {
                enabled.toggle()
                if !enabled {
                    CatalogLocalAudio.shared.stop()
                    CatalogDeviceBattery.shared.stop()
                }
            }
            if enabled {
                Text(tr("Player access and Bluetooth battery readings require separate permission.",
                        "O acesso aos players e a leitura de bateria Bluetooth exigem permissões separadas.",
                        "El acceso a reproductores y las lecturas de batería Bluetooth requieren permisos separados."))
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension View {
    func catalogMediaMenu(_ label: String) -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(label)
            .help(label)
    }
}
