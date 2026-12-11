import AppKit
import SwiftUI

struct WorkstationButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).iconFace().accessibilityHidden(true)
                Text(title).font(Theme.body)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

struct WorkstationConverter: View {
    let copy: (String) -> Void
    @State private var conversion = WorkstationConversion.distance
    @State private var reversed = false
    @State private var input = ""

    var body: some View {
        let units = conversion.symbols(reversed: reversed)
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 5) {
                GridRow {
                    choice(.distance)
                    choice(.length)
                    choice(.temperature)
                }
                GridRow {
                    choice(.mass)
                    choice(.volume)
                    choice(.speed)
                }
            }
            HStack {
                Text("\(units.from) → \(units.to)").font(Theme.title)
                Spacer()
                IconButton("arrow.left.arrow.right", label: tr("Swap units", "Inverter unidades", "Invertir unidades")) {
                    reversed.toggle()
                }
            }
            TextField(tr("Value", "Valor", "Valor"), text: $input)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .padding(8)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
            if let result = conversion.convert(input, reversed: reversed, locale: uiLocale) {
                let formatted = result.formatted(.number.precision(.fractionLength(0...8)).locale(uiLocale))
                WorkstationButton("\(formatted) \(units.to)", symbol: "doc.on.clipboard") {
                    copy("\(formatted) \(units.to)")
                }
                .accessibilityHint(tr("Copy result", "Copiar resultado", "Copiar resultado"))
            } else if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                WarningLine(tr("Enter a valid number.", "Digite um número válido.", "Introduce un número válido."))
            }
        }
    }

    private func choice(_ option: WorkstationConversion) -> some View {
        Chip(option.title, on: conversion == option) {
            conversion = option
            reversed = false
        }
    }
}

struct WorkstationWeb: View {
    let open: (URL?) -> Void
    @State private var input = ""
    @State private var language = Lang.en

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let label = tr("Text to search or translate", "Texto para pesquisar ou traduzir", "Texto para buscar o traducir")
            Text(label).font(Theme.body)
            TextEditor(text: $input)
                .accessibilityLabel(label)
                .font(Theme.body)
                .scrollContentBackground(.hidden)
                .frame(height: 88)
                .padding(5)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
            Text(tr("The chosen website opens in your browser with this text.",
                    "O site escolhido abre no navegador com esse texto.",
                    "El sitio que elijas se abre en el navegador con este texto."))
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
            WorkstationButton(tr("Search DuckDuckGo", "Buscar no DuckDuckGo", "Buscar en DuckDuckGo"), symbol: "magnifyingglass") {
                open(WorkstationRoute.search(input))
            }
            .disabled(WorkstationRoute.search(input) == nil)
            Separator()
            Tag(tr("Translate to", "Traduzir para", "Traducir a"))
            HStack(spacing: 5) {
                languageChip(.en, tr("English", "Inglês", "Inglés"))
                languageChip(.pt, tr("Portuguese", "Português", "Portugués"))
                languageChip(.es, tr("Spanish", "Espanhol", "Español"))
            }
            WorkstationButton(tr("Open Google Translate", "Abrir Google Tradutor", "Abrir Traductor de Google"), symbol: "globe") {
                open(WorkstationRoute.translate(input, to: language))
            }
            .disabled(WorkstationRoute.translate(input, to: language) == nil)
        }
    }

    private func languageChip(_ option: Lang, _ title: String) -> some View {
        Chip(title, on: language == option) { language = option }
    }
}

struct WorkstationTileControls: View {
    let target: NSRunningApplication?
    let trusted: () -> Bool
    let reportError: (String?) -> Void
    @State private var permission: Bool?
    @State private var busy = false
    @State private var candidates: [NSRunningApplication]?
    @State private var selected: NSRunningApplication?

    private var targetApp: NSRunningApplication? {
        guard let app = selected ?? target, !app.isTerminated else { return nil }
        return app
    }

    var body: some View {
        let allowed = permission ?? trusted()
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Moves and resizes the focused window of the app used before opening the palette.",
                    "Move e redimensiona a janela em foco do app usado antes de abrir a paleta.",
                    "Mueve y redimensiona la ventana enfocada de la app usada antes de abrir la paleta."))
                .secondaryText().fixedSize(horizontal: false, vertical: true)
            if !allowed {
                WorkstationButton(
                    tr("Request Accessibility access", "Solicitar acesso de Acessibilidade", "Solicitar acceso de Accesibilidad"),
                    symbol: "lock.open"
                ) {
                    WindowTile.requestPermission()
                    permission = trusted()
                }
                WorkstationButton(tr("Check access", "Verificar acesso", "Comprobar acceso"), symbol: "arrow.clockwise") {
                    permission = trusted()
                }
            }
            if let name = targetApp?.localizedName {
                Text(name).font(Theme.body)
            }
            chooseTarget
            ForEach(WindowTile.allCases, id: \.self) { tile in
                WorkstationButton(tile.title, symbol: "rectangle.split.2x1") { apply(tile) }
                    .disabled(!allowed || busy || targetApp == nil)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permission = trusted()
        }
    }

    private var chooseTarget: some View {
        VStack(alignment: .leading, spacing: 6) {
            WorkstationButton(tr("Choose running app", "Escolher app aberto", "Elegir app abierta"), symbol: "app") {
                if candidates == nil {
                    let ownPID = ProcessInfo.processInfo.processIdentifier
                    candidates = NSWorkspace.shared.runningApplications.filter {
                        $0.processIdentifier != ownPID && $0.activationPolicy == .regular && !$0.isTerminated
                    }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
                } else {
                    candidates = nil
                }
            }
            if let candidates {
                ForEach(candidates, id: \.processIdentifier) { app in
                    if let name = app.localizedName {
                        WorkstationButton(name, symbol: "app") {
                            selected = app
                            self.candidates = nil
                            reportError(nil)
                        }
                    }
                }
                if candidates.isEmpty {
                    Text(tr("No other apps are active.", "Não há outros apps ativos.", "No hay otras apps activas."))
                        .secondaryText()
                }
            }
        }
    }

    private func apply(_ tile: WindowTile) {
        guard let pid = targetApp?.processIdentifier else { return }
        busy = true
        let displays = TilingDisplay.visibleDisplays()
        Task {
            reportError(await Task.detached { tile.apply(to: pid, displays: displays) }.value)
            busy = false
        }
    }
}
