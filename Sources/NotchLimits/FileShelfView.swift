import SwiftUI

@MainActor
struct FileShelfView: View {
    @ObservedObject var shelf: FileShelf
    @AppStorage private var enabled: Bool
    @State private var targeting = false
    private let beforeChoosing: () -> Void

    init(shelf: FileShelf, defaults: UserDefaults, beforeChoosing: @escaping () -> Void) {
        self.shelf = shelf
        _enabled = AppStorage(wrappedValue: false, FileShelf.preferenceKey, store: defaults)
        self.beforeChoosing = beforeChoosing
    }

    var body: some View {
        if enabled {
            Separator()
            content.padding(.top, 8)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Tag(tr("File shelf", "Prateleira de arquivos", "Estante de archivos"))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton("plus", label: tr("Choose files", "Escolher arquivos", "Elegir archivos")) {
                    beforeChoosing()
                    shelf.chooseFiles()
                }
                .disabled(full)
            }
            ForEach(shelf.items) { item in
                row(item)
                Separator()
            }
            Label(hint, systemImage: "tray")
                .font(Theme.body)
                .foregroundStyle(Theme.ring)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(targeting ? Theme.fillOn : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                .overlay {
                    FileShelfDropTarget(enabled: !full, targeting: $targeting, receive: shelf.add)
                        .accessibilityHidden(true)
                }
        }
        .onAppear { shelf.refreshAvailability() }
    }

    private var full: Bool { shelf.items.count >= FileShelf.capacity }

    private var hint: String {
        if full {
            return tr("Shelf full. Remove a reference to add another.",
                      "Prateleira cheia. Remova uma referência para adicionar outra.",
                      "Estante lleno. Quita una referencia para añadir otra.")
        }
        return tr("Drop local files here", "Arraste arquivos locais para cá", "Suelta archivos locales aquí")
    }

    private func row(_ item: FileShelf.Item) -> some View {
        let name = item.url.lastPathComponent
        let reveal = tr("Reveal \(name) in Finder", "Mostrar \(name) no Finder", "Mostrar \(name) en el Finder")
        let remove = tr("Remove \(name) from shelf", "Remover \(name) da prateleira", "Quitar \(name) del estante")
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Label(name, systemImage: "doc")
                    .font(Theme.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !item.available {
                    Text(tr("File unavailable", "Arquivo indisponível", "Archivo no disponible")).secondaryText()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .overlay {
                if item.available {
                    FileShelfDragHandle(file: { shelf.availableURL(item.url) })
                        .accessibilityHidden(true)
                }
            }
            IconButton("folder", label: reveal) {
                if let file = shelf.availableURL(item.url) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
            .disabled(!item.available)
            IconButton("xmark", label: remove) { shelf.remove(item.url) }
        }
        .accessibilityElement(children: .contain)
    }
}

@MainActor
extension FileShelf {
    func chooseFiles() {
        let picker = NSOpenPanel()
        picker.title = tr("Add to file shelf", "Adicionar à prateleira de arquivos", "Añadir al estante de archivos")
        picker.prompt = tr("Add", "Adicionar", "Añadir")
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        picker.begin { response in
            if response == .OK { self.add(picker.urls) }
        }
    }
}
