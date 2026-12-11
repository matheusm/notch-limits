import SwiftUI

@MainActor
struct FileActionsView: View {
    @ObservedObject var shelf: FileShelf
    @ObservedObject var capture: FileActionsCaptureSession
    @State private var action: FileAction = .plainText
    @State private var selected: [URL] = []
    @State private var text = ""
    @State private var output: URL?
    @State private var error: String?
    @State private var status: String?
    @State private var busy = false
    @State private var ejectVolume: URL?
    @State private var confirmEject = false
    @State private var downloadTask: Task<Void, Never>?
    init(shelf: FileShelf, initialAction: FileAction = .plainText, capture: FileActionsCaptureSession? = nil) {
        self.shelf = shelf
        self.capture = capture ?? FileActionsCaptureSession()
        _action = State(initialValue: initialAction)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(FileActions.title).font(Theme.title).accessibilityAddTraits(.isHeader)
                actionMenu.disabled(busy || capture.phase != .idle)
                if let hint = action.hint { Text(hint).secondaryText() }
                Separator()
                if action.needsFiles { files.disabled(busy) }
                if action.needsText || [.ocr, .qr].contains(action) { textArea.disabled(busy) }
                if action.capturesScreen {
                    FileActionsCaptureControls(action: action, session: capture, shelf: shelf)
                } else {
                    controls
                }
                feedback
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: Theme.panelWidth)
        .frame(height: 280)
        .background(Theme.ground)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .onChange(of: action) { _, _ in reset() }
        .onChange(of: shelf.items) { _, items in selected.removeAll { url in !items.contains { $0.url == url } } }
        .onAppear { shelf.refreshAvailability() }
        .onDisappear { downloadTask?.cancel() }
        .confirmationDialog(
            ejectPrompt,
            isPresented: $confirmEject,
            titleVisibility: .visible
        ) {
            Button(tr("Eject", "Ejetar", "Expulsar")) {
                guard let volume = ejectVolume else { return }
                run { try await eject(volume) }
            }
        }
    }

    private var ejectPrompt: String {
        let name = ejectVolume?.lastPathComponent ?? ""
        return tr("Eject \(name)?", "Ejetar \(name)?", "¿Expulsar \(name)?")
    }

    private var actionMenu: some View {
        Menu {
            ForEach(FileAction.allCases) { choice in Button(choice.title) { action = choice } }
        } label: {
            HStack {
                Text(action.title).font(Theme.body)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(Theme.icon).accessibilityHidden(true)
            }
            .padding(8)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .accessibilityLabel(tr("Action: \(action.title)", "Ação: \(action.title)", "Acción: \(action.title)"))
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Tag(tr("File shelf", "Prateleira de arquivos", "Estante de archivos"))
                Spacer()
                IconButton("plus", label: tr("Choose files", "Escolher arquivos", "Elegir archivos")) {
                    shelf.chooseFiles()
                }
                .disabled(shelf.items.count >= FileShelf.capacity)
            }
            if shelf.items.isEmpty {
                Text(tr("Choose files to stage.", "Escolha arquivos para preparar.", "Elige archivos para preparar.")).secondaryText()
            }
            if shelf.items.count == FileShelf.capacity {
                Text(tr(
                    "Shelf full. Remove a reference to make room.",
                    "Prateleira cheia. Remova uma referência.",
                    "Estante lleno. Quita una referencia."
                )).secondaryText()
            }
            ForEach(shelf.items) { item in
                HStack(spacing: 6) {
                    fileRow(item)
                    IconButton("xmark", label: tr("Remove file reference", "Remover referência", "Quitar referencia")) {
                        shelf.remove(item.url)
                    }
                }
                Separator()
            }
        }
    }

    private func fileRow(_ item: FileShelf.Item) -> some View {
        let index = selected.firstIndex(of: item.url)
        return Button {
            if let index {
                selected.remove(at: index)
            } else if action.multiple {
                selected.append(item.url)
            } else {
                selected = [item.url]
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: index == nil ? "circle" : "checkmark.circle").accessibilityHidden(true)
                Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Spacer()
                if action.multiple, let index { Text("\(index + 1)").monospacedDigit() }
            }
            .font(Theme.body)
            .foregroundStyle(index == nil ? Theme.ring : .white)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(index == nil ? [] : .isSelected)
        .disabled(!item.available)
    }

    private var textArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            let label = action.needsText ? tr("Text", "Texto", "Texto") : tr("Result", "Resultado", "Resultado")
            Tag(label)
            TextEditor(text: $text)
                .font(Theme.body)
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 66)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel(label)
            HStack(spacing: 8) {
                if action.needsText {
                    FileActionButton(tr("Read clipboard", "Ler área de transferência", "Leer portapapeles"), action: readClipboard)
                }
                FileActionButton(tr("Copy text", "Copiar texto", "Copiar texto"), action: copyText).disabled(text.isEmpty)
                Spacer()
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if action != .plainText {
                FileActionButton(action.title, action: perform).disabled(busy || !canRun)
            }
            if busy && action == .download {
                FileActionButton(tr("Cancel", "Cancelar", "Cancelar")) { downloadTask?.cancel() }
            }
            Spacer()
        }
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let message = action.capturesScreen ? capture.error : error {
                WarningLine(message).fixedSize(horizontal: false, vertical: true)
            }
            if let status { Text(status).secondaryText().textSelection(.enabled) }
            if let output = action.capturesScreen ? capture.output : output {
                HStack {
                    Text(output.lastPathComponent).font(Theme.body).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    IconButton("folder", label: tr("Reveal in Finder", "Mostrar no Finder", "Mostrar en Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([output])
                    }
                }
            }
        }
    }

    private var canRun: Bool {
        if action.needsText { return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !action.needsFiles { return true }
        let minimum = [.gif, .mergePDF].contains(action) ? 2 : 1
        return selected.count >= minimum
    }

    private func reset() {
        capture.clearFeedback()
        selected = action.multiple ? selected : Array(selected.prefix(1))
        error = nil
        status = nil
        output = nil
        if !action.needsText { text = "" }
    }

    private func readClipboard() {
        if let text = FileActions.clipboardText() {
            self.text = text
            error = nil
            status = nil
        } else {
            error = FileActionError.noResult.localizedDescription
        }
    }

    private func copyText() {
        if ClipboardPasteboard.system.writeText(text) {
            status = tr("Copied as plain text", "Copiado como texto simples", "Copiado como texto sin formato")
        } else {
            error = FileActionError.output.localizedDescription
        }
    }
}

private extension FileActionsView {
    func perform() {
        let choice = action
        if choice == .cleanLink {
            cleanLink()
        } else if choice == .download {
            download()
        } else if choice == .eject {
            run { try await chooseDrive() }
        } else {
            run { try await processFiles(choice) }
        }
    }

    func cleanLink() {
        guard let result = FileActions.cleanLink(text) else {
            error = FileActionError.invalidInput.localizedDescription
            return
        }
        error = nil
        if result == text {
            status = tr(
                "No recognized tracking parameters",
                "Nenhum parâmetro de rastreamento reconhecido",
                "Ningún parámetro de seguimiento reconocido"
            )
        } else {
            text = result
            status = tr(
                "Link cleaned. Copy the result to reuse it.",
                "Link limpo. Copie o resultado para reutilizá-lo.",
                "Enlace limpio. Copia el resultado para reutilizarlo."
            )
        }
    }

    @discardableResult
    func run(_ operation: @escaping @MainActor () async throws -> Void) -> Task<Void, Never> {
        busy = true
        error = nil
        output = nil
        status = tr("Working…", "Processando…", "Procesando…")
        return Task {
            defer { busy = false }
            do {
                try await operation()
                if status == tr("Working…", "Processando…", "Procesando…") { status = nil }
            } catch {
                if Task.isCancelled, !(error is DownloadPublicationError) {
                    status = tr("Canceled", "Cancelado", "Cancelado")
                } else {
                    status = nil
                    self.error = error.localizedDescription
                }
            }
        }
    }

    func processFiles(_ choice: FileAction) async throws {
        let sources = selected.compactMap { shelf.availableURL($0) }
        guard let first = sources.first, sources.count == selected.count else { throw FileActionError.invalidInput }
        switch choice {
        case .ocr, .qr:
            text = ""
            text = try await Task.detached(priority: .userInitiated) {
                try FileActions.checkRegularFile(first)
                return try FileActions.recognize(first, qr: choice == .qr)
            }.value
            guard !text.isEmpty else { throw FileActionError.noResult }
        case .airDrop:
            guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: sources)
            else { throw FileActionError.unavailable }
            service.perform(withItems: sources)
        default:
            guard let name = choice.outputName(sources), let folder = await FileActions.chooseOutputFolder() else { return }
            let destination = folder.appendingPathComponent(name)
            try await Task.detached(priority: .userInitiated) {
                if choice == .videoGIF {
                    try await FileActions.exportVideoGIF(first, to: destination)
                } else {
                    try choice.export(sources, to: destination)
                }
            }.value
            stageOutput(destination)
            if choice == .markup {
                guard let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") else {
                    throw FileActionError.unavailable
                }
                _ = try await NSWorkspace.shared.open([destination], withApplicationAt: preview, configuration: .init())
            }
        }
    }

    func stageOutput(_ destination: URL) {
        output = destination
        shelf.add([destination])
        status = nil
    }

    func chooseDrive() async throws {
        let prompt = tr("Select drive", "Selecionar unidade", "Elegir unidad")
        guard let folder = await FileActions.chooseFolder(prompt: prompt, canCreateDirectories: false) else { return }
        let volume = try FileActions.ejectableVolume(containing: folder)
        guard folder.resolvingSymlinksInPath().path == volume.resolvingSymlinksInPath().path else {
            throw FileActionError.invalidInput
        }
        ejectVolume = volume
        confirmEject = true
    }

    func eject(_ volume: URL) async throws {
        guard try FileActions.ejectableVolume(containing: volume) == volume else { throw FileActionError.unavailable }
        try await Task.detached(priority: .userInitiated) { try NSWorkspace.shared.unmountAndEjectDevice(at: volume) }.value
        shelf.refreshAvailability()
        status = tr("Drive ejected", "Unidade ejetada", "Unidad expulsada")
    }

    func download() {
        guard let url = FileActions.downloadURL(text) else {
            error = FileActionError.invalidInput.localizedDescription
            return
        }
        downloadTask = run {
            guard let folder = await FileActions.chooseOutputFolder() else { return }
            try Task.checkCancellation()
            let destination = folder.appendingPathComponent(FileActions.downloadName(for: url))
            let result = try await FileActions.download(url, to: destination) { transferred, expected in
                await MainActor.run {
                    let received = ByteCountFormatter.string(fromByteCount: Int64(transferred), countStyle: .file)
                    if expected > 0 {
                        let total = ByteCountFormatter.string(fromByteCount: expected, countStyle: .file)
                        status = "\(received) / \(total)"
                    } else {
                        status = received
                    }
                }
            }
            result.publishNotice(to: .shared, enabled: { UserDefaults.standard.bool(forKey: FileActions.preferenceKey) })
            if !Task.isCancelled { stageOutput(destination) }
        }
    }
}
