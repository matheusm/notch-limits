import SwiftUI

@MainActor
struct DeveloperToolsSection: View {
    @ObservedObject var tools: DeveloperTools
    let accounts: [Account]
    let beforeOpeningWindow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Separator()
            HStack {
                Tag(developerToolsTitle)
                Spacer()
                areaChip(.terminal)
            }
            HStack(spacing: 6) {
                areaChip(.tokens)
                areaChip(.homebrew)
            }
            HStack(spacing: 6) {
                areaChip(.ports)
                areaChip(.completion)
            }
            if tools.area == .terminal {
                ToolAction(tr("Open Terminal", "Abrir Terminal", "Abrir Terminal")) {
                    tools.openTerminal(beforeOpening: beforeOpeningWindow)
                }
            }
            if tools.terminalUnavailable {
                WarningLine(tr("Terminal couldn’t open.", "Não foi possível abrir o Terminal.", "No se pudo abrir Terminal."))
            }
            if tools.area == .completion {
                completion
            } else if let reading = tools.reading {
                DeveloperReadingView(reading: reading)
            } else if tools.area != nil {
                Text(tr("Reading local data…", "Lendo dados locais…", "Leyendo datos locales…")).secondaryText()
            }
        }
    }

    private func areaChip(_ area: DeveloperTools.Area) -> some View {
        Chip(area.title, on: tools.area == area) {
            Task { await tools.select(area, accounts: accounts) }
        }
        .disabled(tools.readingInProgress)
    }

    private var completion: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch tools.completion {
            case .idle:
                Text(tr(
                    "Copy the watcher, paste it in zsh or bash, then prefix your command with notch_done.",
                    "Copie o monitor, cole no zsh ou bash e execute seu comando com o prefixo notch_done.",
                    "Copia el monitor, pégalo en zsh o bash y ejecuta tu comando con el prefijo notch_done."
                )).secondaryText()
            case .waiting:
                Text(tr(
                    "Waiting up to eight hours. In Terminal, paste the watcher and run, for example, notch_done swift build.",
                    "Aguardando por até oito horas. No Terminal, cole o monitor e execute, por exemplo, notch_done swift build.",
                    "Esperando hasta ocho horas. En Terminal, pega el monitor y ejecuta, por ejemplo, notch_done swift build."
                )).secondaryText()
            case .finished(let code):
                Text(DeveloperTools.exitText(code)).font(Theme.title)
            case .expired:
                Text(tr("The watch expired.", "O monitor expirou.", "El monitor caducó.")).secondaryText()
            case .unavailable:
                WarningLine(tr("The watch couldn’t start.", "Não foi possível iniciar o monitor.", "No se pudo iniciar el monitor."))
            }
            if tools.completion == .waiting {
                ToolAction(tr("Cancel watch", "Cancelar monitor", "Cancelar monitor"), action: tools.stopWatching)
            } else {
                ToolAction(tr("Copy shell watcher", "Copiar monitor do shell", "Copiar monitor de shell")) {
                    guard let script = tools.startWatching() else { return }
                    let item = NSPasteboardItem()
                    item.setString(script, forType: .string)
                    item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    if !pasteboard.writeObjects([item]) { tools.stopWatching() }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor
struct DeveloperToolsSettings: View {
    @ObservedObject var tools: DeveloperTools
    @AppStorage private var enabled: Bool

    init(tools: DeveloperTools, defaults: UserDefaults) {
        self.tools = tools
        _enabled = AppStorage(wrappedValue: false, DeveloperTools.preferenceKey, store: defaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(developerToolsTitle)
            Chip(tr("Show developer tools", "Mostrar ferramentas de desenvolvimento", "Mostrar herramientas de desarrollo"), on: enabled) {
                enabled.toggle()
                if !enabled { tools.reset() }
            }
            if enabled {
                notificationControl
            }
        }
    }

    private var notificationControl: some View {
        VStack(alignment: .leading, spacing: 6) {
            if tools.notificationAllowed == true {
                Text(tr(
                    "Command completion banners enabled until the app quits.",
                    "Avisos de comando ativos até fechar o app.",
                    "Avisos de finalización activos hasta salir de la app."
                )).secondaryText()
            } else {
                ToolAction(
                    tr("Allow command completion banners", "Permitir avisos de fim de comando", "Permitir avisos de fin de comando"),
                    action: tools.requestCompletionNotifications
                )
            }
            if tools.notificationAllowed == false {
                Text(tr(
                    "Banners are unavailable. Exit status appears in the developer panel.",
                    "Avisos indisponíveis. O código de saída aparece no painel de ferramentas.",
                    "Avisos no disponibles. El código de salida aparece en el panel de herramientas."
                )).secondaryText()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ToolAction: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.control)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.fillOn, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private var developerToolsTitle: String {
    tr("Developer tools", "Ferramentas de desenvolvimento", "Herramientas de desarrollo")
}

private extension DeveloperTools.Area {
    var title: String {
        switch self {
        case .tokens: tr("Tokens", "Tokens", "Tokens")
        case .homebrew: "Homebrew"
        case .ports: tr("Ports", "Portas", "Puertos")
        case .completion: tr("Completion", "Conclusão", "Finalización")
        case .terminal: tr("Terminal", "Terminal", "Terminal")
        }
    }
}

struct DeveloperReadingView: View {
    let reading: DeveloperTools.Reading

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            switch reading {
            case .tokens(let totals): tokenRows(totals)
            case .packages(let packages): packageRows(packages)
            case .ports(let ports): portRows(ports)
            case .terminal(let processes): terminalRows(processes)
            case .unavailable:
                WarningLine(tr("Local inspection failed.", "A consulta local falhou.", "La inspección local falló."))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tokenRows(_ totals: [DeveloperTokenSource: DeveloperTokenTotal]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr(
                "Recorded tokens · up to 12 recent local files per CLI",
                "Tokens registrados · até 12 arquivos locais recentes por CLI",
                "Tokens registrados · hasta 12 archivos locales recientes por CLI"
            )).secondaryText()
            ForEach(DeveloperTokenSource.allCases, id: \.self) { source in
                row(source.rawValue, value: totals[source].flatMap { $0.total > 0 ? countText($0.total) : nil } ?? "—")
            }
            if let claude = totals[.claude], claude.pricedTokens > 0 {
                let amount = claude.estimatedUSD.formatted(.currency(code: "USD").precision(.fractionLength(2...6)).locale(uiLocale))
                let tokens = countText(claude.pricedTokens)
                row(tr("Est. Sonnet API equivalent", "Equivalente estimado de API Sonnet", "Equivalente estimado de API Sonnet"),
                    value: amount)
                Text(tr(
                    "USD list prices for \(tokens) Sonnet 4.6/5.5 tokens. Subscription charges and extras are excluded.",
                    "Preços de tabela em USD para \(tokens) tokens Sonnet 4.6/5.5. Mensalidades e extras ficam fora.",
                    "Precios de lista en USD para \(tokens) tokens Sonnet 4.6/5.5. Excluye suscripciones y extras."
                )).secondaryText()
            } else {
                Text(tr(
                    "— means no recorded tokens in the sample.",
                    "— indica ausência de tokens na amostra.",
                    "— indica que no hay tokens en la muestra."
                )).secondaryText()
            }
        }
    }

    private func packageRows(_ packages: [DeveloperInspection.Package]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr(
                "Installed formulae and casks · standard macOS paths",
                "Fórmulas e casks instalados · caminhos padrão do macOS",
                "Fórmulas y casks instalados · rutas estándar de macOS"
            )).secondaryText()
            ForEach(Array(packages.prefix(16)), id: \.self) { package in
                let kind = package.isCask ? tr("Cask", "Cask", "Cask") : tr("Formula", "Fórmula", "Fórmula")
                row(package.name, value: "\(kind) · \(package.prefix)")
            }
            listStatus(packages.count, empty: tr(
                "No packages found in /opt/homebrew or /usr/local.",
                "Nenhum pacote encontrado em /opt/homebrew ou /usr/local.",
                "Sin paquetes en /opt/homebrew ni /usr/local."
            ))
        }
    }

    private func portRows(_ ports: [DeveloperInspection.Listener]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr(
                "TCP listeners visible to this account",
                "Portas TCP em escuta visíveis para esta conta",
                "Puertos TCP en escucha visibles para esta cuenta"
            )).secondaryText()
            ForEach(Array(ports.prefix(16)), id: \.self) { port in
                row(port.endpoint, value: "\(port.process) · \(port.pid)")
            }
            listStatus(ports.count, empty: tr(
                "No visible TCP listeners.", "Nenhuma porta TCP em escuta visível.", "No hay puertos TCP en escucha visibles."
            ))
        }
    }

    private func terminalRows(_ processes: [DeveloperInspection.TerminalProcess]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr(
                "Foreground processes in your terminals",
                "Processos em primeiro plano nos seus terminais",
                "Procesos en primer plano de tus terminales"
            )).secondaryText()
            ForEach(Array(processes.prefix(16)), id: \.self) { process in
                row(process.device, value: "\(process.process) · \(process.pid)")
            }
            listStatus(processes.count, empty: tr(
                "No terminal processes found.", "Nenhum processo de terminal encontrado.", "Sin procesos de terminal."
            ))
        }
    }

    private func row(_ title: String, value: String) -> some View {
        HStack {
            Text(title).font(Theme.body).lineLimit(1).truncationMode(.middle).help(title)
            Spacer()
            Text(value).font(Theme.caption.monospacedDigit()).lineLimit(1).truncationMode(.middle).help(value)
        }
    }

    @ViewBuilder
    private func listStatus(_ count: Int, empty: String) -> some View {
        if count == 0 {
            Text(empty).secondaryText()
        } else if count > 16 {
            Text(tr("Showing 16 of \(count)", "Mostrando 16 de \(count)", "Mostrando 16 de \(count)")).secondaryText()
        }
    }

    private func countText(_ count: Int) -> String {
        count.formatted(.number.locale(uiLocale))
    }
}
