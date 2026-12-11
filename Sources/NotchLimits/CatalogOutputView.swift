import SwiftUI

@MainActor
struct CatalogOutputView: View {
    @ObservedObject private var battery = CatalogDeviceBattery.shared
    @State private var output: CatalogOutputState
    @State private var failed = false
    private let preview: CatalogOutputState?
    private let beforePermission: () -> Void

    init(preview: CatalogOutputState?, beforePermission: @escaping () -> Void) {
        self.preview = preview
        self.beforePermission = beforePermission
        _output = State(initialValue: preview ?? CatalogOutputState())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                let name = output.devices.first(where: { $0.id == output.selected })?.name
                Text(name ?? tr("Output unavailable", "Saída indisponível", "Salida no disponible"))
                    .font(Theme.body)
                    .lineLimit(1)
                outputPicker
                Spacer(minLength: 4)
                muteControl
                volumeControls
            }
            if failed {
                WarningLine(tr(
                    "Couldn't change the sound output.",
                    "Não foi possível alterar a saída de som.",
                    "No se pudo cambiar la salida de sonido."
                ))
            }
            if output.selected != nil && (output.volume == nil || output.muted == nil) {
                Text(tr(
                    "This device limits software sound controls.",
                    "Este dispositivo limita os controles de som por software.",
                    "Este dispositivo limita los controles de sonido por software."
                )).secondaryText()
            }
            batteryControls
        }
        .task {
            guard preview == nil else { return }
            repeat {
                output = CatalogAudioOutput.snapshot()
                try? await Task.sleep(for: .seconds(2))
            } while !Task.isCancelled
        }
    }

    private var outputPicker: some View {
        let label = tr("Default audio output", "Saída de áudio padrão", "Salida de audio predeterminada")
        return Menu {
            ForEach(output.devices) { device in
                Button {
                    change { CatalogAudioOutput.select(device.id) }
                } label: {
                    if device.id == output.selected {
                        Label(device.name, systemImage: "checkmark")
                    } else {
                        Text(device.name)
                    }
                }
                .disabled(device.id == output.selected)
            }
        } label: {
            Image(systemName: "speaker.wave.2").accessibilityLabel(label).iconFace()
        }
        .catalogMediaMenu(label)
        .disabled(!output.canSelect || output.devices.isEmpty)
    }

    @ViewBuilder
    private var muteControl: some View {
        if let id = output.selected, let muted = output.muted {
            let label = muted ? tr("Unmute output", "Reativar som", "Activar sonido")
                : tr("Mute output", "Silenciar saída", "Silenciar salida")
            IconButton(muted ? "speaker.slash.fill" : "speaker.fill", label: label) {
                change { CatalogAudioOutput.setMuted(!muted, device: id) }
            }
            .accessibilityValue(muted ? tr("Muted", "Silenciada", "Silenciada") : tr("Unmuted", "Com som", "Con sonido"))
            .disabled(!output.canMute)
        }
    }

    @ViewBuilder
    private var volumeControls: some View {
        if let id = output.selected, let volume = output.volume {
            let canAdjust = output.canAdjustVolume
            IconButton("minus", label: tr("Lower volume", "Diminuir volume", "Bajar volumen")) {
                change { CatalogAudioOutput.setVolume(max(0, volume - 0.05), device: id) }
            }
            .disabled(!canAdjust || volume <= 0)
            let percent = volume.formatted(.percent.precision(.fractionLength(0)).locale(uiLocale))
            Text(percent)
                .font(Theme.control.monospacedDigit())
                .accessibilityLabel(tr("Output volume", "Volume da saída", "Volumen de salida"))
                .accessibilityValue(percent)
            IconButton("plus", label: tr("Raise volume", "Aumentar volume", "Subir volumen")) {
                change { CatalogAudioOutput.setVolume(min(1, volume + 0.05), device: id) }
            }
            .disabled(!canAdjust || volume >= 1)
        }
    }

    private var batteryControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            let readLabel = tr("Read device battery", "Ler bateria do dispositivo", "Leer batería del dispositivo")
            let busyLabel = tr("Reading device battery…", "Lendo bateria do dispositivo…", "Leyendo batería del dispositivo…")
            Chip(battery.busy ? busyLabel : readLabel, on: false) {
                battery.read(beforePermission: beforePermission)
            }
            .disabled(battery.busy)
            if let message = battery.message { Text(message).secondaryText().fixedSize(horizontal: false, vertical: true) }
            ForEach(battery.readings) { reading in
                HStack {
                    Text(reading.name).secondaryText().lineLimit(1)
                    Spacer()
                    Text(reading.percent.formatted(.number.locale(uiLocale)) + "%").font(Theme.control.monospacedDigit())
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func change(_ action: () -> Bool) {
        guard preview == nil else { return }
        failed = !action()
        output = CatalogAudioOutput.snapshot()
    }
}
