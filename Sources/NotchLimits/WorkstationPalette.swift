import AppKit
import ApplicationServices
import SwiftUI

enum WorkstationCommand: String, CaseIterable {
    case conversion, emoji, web, tile, color, configure, shortcuts, home, spaces, stocks

    static var paletteTitle: String { tr("Command palette", "Paleta de comandos", "Paleta de comandos") }

    var title: String {
        switch self {
        case .conversion: tr("Convert units", "Converter unidades", "Convertir unidades")
        case .emoji: tr("Find emoji", "Buscar emojis", "Buscar emojis")
        case .web: tr("Search the web or translate", "Pesquisar na web ou traduzir", "Buscar en la web o traducir")
        case .tile: tr("Tile the previous window", "Organizar a janela anterior", "Organizar la ventana anterior")
        case .color: tr("Sample a screen color", "Capturar uma cor da tela", "Muestrear un color de la pantalla")
        case .configure: tr("Manage actions and favorites", "Gerenciar ações e favoritos", "Gestionar acciones y favoritos")
        case .shortcuts: tr("Open Shortcuts", "Abrir Atalhos", "Abrir Atajos")
        case .home: tr("Open Home", "Abrir Casa", "Abrir Casa")
        case .spaces: tr("Open Mission Control", "Abrir Mission Control", "Abrir Mission Control")
        case .stocks: tr("Open Stocks", "Abrir Bolsa", "Abrir Bolsa")
        }
    }

    var symbol: String {
        switch self {
        case .conversion: "arrow.left.arrow.right"
        case .emoji: "face.smiling"
        case .web: "globe"
        case .tile: "rectangle.split.2x1"
        case .color: "eyedropper"
        case .configure: "slider.horizontal.3"
        case .shortcuts: "square.stack"
        case .home: "house"
        case .spaces: "rectangle.3.group"
        case .stocks: "chart.line.uptrend.xyaxis"
        }
    }

    var bundleID: String? {
        switch self {
        case .shortcuts: "com.apple.shortcuts"
        case .home: "com.apple.Home"
        case .spaces: "com.apple.exposelauncher"
        case .stocks: "com.apple.stocks"
        default: nil
        }
    }
}

struct WorkstationSection: View {
    @AppStorage private var enabled: Bool
    @AppStorage private var data: Data
    @State private var failure: String?
    @State private var copied: String?
    let defaults: UserDefaults
    let beforeOpening: () -> Void

    init(defaults: UserDefaults, beforeOpening: @escaping () -> Void) {
        self.defaults = defaults
        self.beforeOpening = beforeOpening
        _enabled = AppStorage(wrappedValue: false, WorkstationLibrary.enabledKey, store: defaults)
        _data = AppStorage(wrappedValue: Data(), WorkstationLibrary.dataKey, store: defaults)
    }

    var body: some View {
        if enabled {
            let favorites = WorkstationLibrary(data: data).favorites
            VStack(alignment: .leading, spacing: 8) {
                Separator()
                HStack {
                    Tag(tr("Workstation", "Estação de trabalho", "Estación de trabajo"))
                    Spacer()
                    IconButton("magnifyingglass", label: WorkstationCommand.paletteTitle) {
                        WorkstationWindow.shared.show(defaults: defaults, beforeOpening: beforeOpening)
                    }
                }
                if !favorites.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), alignment: .leading, spacing: 5) {
                        ForEach(favorites) { action in
                            WorkstationButton(action.title, symbol: action.kind.symbol) { run(action) }
                                .lineLimit(1)
                                .help(action.title)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(tr("Favorites", "Favoritos", "Favoritos"))
                }
                if let failure { WarningLine(failure) }
                if let copied { Text(copied).secondaryText() }
            }
            .padding(.top, 8)
        }
    }

    private func run(_ action: WorkstationAction) {
        failure = nil
        copied = nil
        if action.kind != .snippet {
            beforeOpening()
            QuotaPanel.shared.dismiss()
        }
        Task {
            failure = await WorkstationPlatform.run(action)
            if failure == nil && action.kind == .snippet {
                copied = tr("Copied \(action.title)", "\(action.title) copiado", "Se copió \(action.title)")
            } else if let failure, action.kind != .snippet {
                WorkstationWindow.shared.show(defaults: defaults, beforeOpening: {}, initialError: failure)
            }
        }
    }
}

@MainActor
struct WorkstationPalette: View {
    @AppStorage private var data: Data
    @State private var apps: [WorkstationAction]
    @State private var page: WorkstationCommand?
    @State private var query = ""
    @State private var failure: String?
    @State private var copied = false
    @State private var opening = false
    @State private var sampler: NSColorSampler?
    @State private var sample: String?
    @FocusState private var searchFocused: Bool
    private let loadApps: Bool
    private let target: NSRunningApplication?
    private let height: CGFloat
    private let trusted: () -> Bool

    init(
        defaults: UserDefaults,
        target: NSRunningApplication?,
        applications: [WorkstationAction]? = nil,
        page: WorkstationCommand? = nil,
        height: CGFloat = 470,
        trusted: @escaping () -> Bool = AXIsProcessTrusted,
        initialError: String? = nil
    ) {
        _data = AppStorage(wrappedValue: Data(), WorkstationLibrary.dataKey, store: defaults)
        _apps = State(initialValue: applications ?? [])
        _page = State(initialValue: page)
        _failure = State(initialValue: initialError)
        loadApps = applications == nil
        self.target = target
        self.height = height
        self.trusted = trusted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading
            if page == nil { search }
            if let failure { WarningLine(failure).fixedSize(horizontal: false, vertical: true) }
            if copied { Text(tr("Copied", "Copiado", "Copiado")).secondaryText() }
            Separator()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(width: Theme.panelWidth, height: height)
        .background(Theme.ground)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .task {
            guard loadApps else { return }
            apps = await Task.detached(priority: .userInitiated) { WorkstationPlatform.installedApplications() }.value
        }
        .defaultFocus($searchFocused, true)
    }

    private var heading: some View {
        HStack(spacing: 8) {
            if page != nil {
                IconButton("chevron.left", label: WorkstationCommand.paletteTitle) {
                    page = nil
                    failure = nil
                    copied = false
                    searchFocused = true
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
            Text(page?.title ?? WorkstationCommand.paletteTitle).font(Theme.title)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if page == nil {
                IconButton("plus", label: tr("Add application", "Adicionar aplicativo", "Añadir aplicación")) { chooseApp() }
            }
        }
    }

    private var search: some View {
        TextField(tr("Find apps and commands", "Buscar apps e comandos", "Buscar apps y comandos"), text: $query)
            .textFieldStyle(.plain)
            .font(Theme.body)
            .padding(8)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
            .focused($searchFocused)
            .onSubmit {
                guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                if let item = matchingCustom.first {
                    run(item)
                } else if let command = matchingCommands.first {
                    select(command)
                } else if let app = matchingApps.first {
                    run(app)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .conversion: WorkstationConverter(copy: copy)
        case .emoji: WorkstationEmoji(copy: copy)
        case .web: WorkstationWeb { failure = WorkstationPlatform.openURL($0) }
        case .tile: WorkstationTileControls(target: target, trusted: trusted) { failure = $0 }
        case .color: colorSampler
        case .configure: WorkstationCustomActions(data: $data)
        default: results
        }
    }

    private var library: WorkstationLibrary { WorkstationLibrary(data: data) }

    private var matchingCommands: [WorkstationCommand] {
        WorkstationCommand.allCases.filter { WorkstationSearch.matches($0.title, query: query) }
    }

    private var matchingCustom: [WorkstationAction] {
        library.actions.filter { $0.kind != .app && matches($0) }
    }

    private var matchingApps: [WorkstationAction] {
        var all = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        for app in library.actions where app.kind == .app { all[app.id] = app }
        return all.values.filter(matches).sorted {
            let compare = $0.title.localizedStandardCompare($1.title)
            return compare == .orderedSame ? $0.id < $1.id : compare == .orderedAscending
        }
    }

    private func matches(_ action: WorkstationAction) -> Bool {
        WorkstationSearch.matches("\(action.title) \(action.kind.title)", query: query)
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 5) {
            let commands = matchingCommands
            let actions = matchingCustom
            let apps = matchingApps
            if !actions.isEmpty {
                Tag(tr("Saved actions", "Ações salvas", "Acciones guardadas"))
                ForEach(actions) { actionRow($0) }
            }
            if !commands.isEmpty {
                Tag(tr("Commands", "Comandos", "Comandos"))
                ForEach(commands, id: \.self) { command in
                    WorkstationButton(command.title, symbol: command.symbol) { select(command) }
                }
            }
            if !apps.isEmpty {
                Tag(tr("Applications", "Aplicativos", "Aplicaciones"))
                ForEach(apps) { actionRow($0) }
            }
            if commands.isEmpty && actions.isEmpty && apps.isEmpty {
                Text(tr("No matches", "Nenhum resultado", "Sin resultados")).secondaryText()
            }
        }
        .disabled(opening)
    }

    private func actionRow(_ action: WorkstationAction) -> some View {
        let isFavorite = library.isFavorite(action)
        return HStack {
            WorkstationButton(action.title, symbol: action.kind.symbol) { run(action) }
                .help(action.kind == .app ? action.value : action.kind.title)
            let label = isFavorite ? tr("Unpin \(action.title)", "Desafixar \(action.title)", "Desanclar \(action.title)")
                : tr("Pin \(action.title)", "Fixar \(action.title)", "Anclar \(action.title)")
            IconButton(isFavorite ? "star.fill" : "star", label: label) {
                var updated = library
                if updated.toggleFavorite(action) {
                    data = updated.data
                } else {
                    failure = tr(
                        "Favorites or saved actions are full.",
                        "Favoritos ou ações salvas estão cheios.",
                        "Los favoritos o las acciones guardadas están llenos."
                    )
                }
            }
        }
    }

    private func chooseApp() {
        WorkstationPlatform.chooseApplication { action in
            guard let action else {
                failure = tr("Select a valid application.", "Selecione um aplicativo válido.", "Selecciona una aplicación válida.")
                return
            }
            var updated = library
            if updated.save(action) {
                data = updated.data
                query = action.title
                failure = nil
            } else {
                failure = WorkstationCustomActions.full
            }
        }
    }

    private func select(_ command: WorkstationCommand) {
        failure = nil
        copied = false
        if let bundle = command.bundleID {
            opening = true
            Task {
                failure = await WorkstationPlatform.openSystemApp(bundle)
                opening = false
            }
        } else {
            page = command
        }
    }

    private func run(_ action: WorkstationAction) {
        guard !opening else { return }
        opening = true
        copied = false
        Task {
            failure = await WorkstationPlatform.run(action)
            copied = action.kind == .snippet && failure == nil
            opening = false
        }
    }

    private func copy(_ text: String) {
        copied = WorkstationPlatform.copy(text)
        failure = copied ? nil : tr("Could not copy text.", "Não foi possível copiar.", "No se pudo copiar.")
    }

    private var colorSampler: some View {
        VStack(alignment: .leading, spacing: 8) {
            WorkstationButton(tr("Pick a pixel", "Escolher um pixel", "Elegir un píxel"), symbol: "eyedropper") {
                let picker = NSColorSampler()
                sampler = picker
                picker.show { color in
                    let hex = color.flatMap(WorkstationPlatform.hex)
                    Task { @MainActor in
                        sample = hex
                        sampler = nil
                    }
                }
            }
            .disabled(sampler != nil)
            if let sample {
                WorkstationButton(sample, symbol: "doc.on.clipboard") { copy(sample) }
                    .accessibilityHint(tr("Copy color code", "Copiar código da cor", "Copiar código de color"))
            }
        }
    }
}
