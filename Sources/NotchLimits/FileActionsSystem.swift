import AppKit

extension FileActions {
    @MainActor
    static func clipboardText(from pasteboard: ClipboardPasteboard = .system) -> String? {
        let version = pasteboard.changeCount()
        guard let item = pasteboard.readItem(), item.types.contains(.string),
              !item.types.contains(where: { ClipboardHistory.isPrivate($0) }),
              pasteboard.changeCount() == version, let data = item.readData(),
              pasteboard.changeCount() == version,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return data.starts(with: [0xef, 0xbb, 0xbf]) ? "\u{feff}" + text : text
    }

    static func ejectableVolume(containing url: URL) throws -> URL {
        let keys: Set<URLResourceKey> = [
            .volumeURLKey, .volumeIsRootFileSystemKey, .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsLocalKey,
        ]
        let values = try url.resourceValues(forKeys: keys)
        guard let volume = values.volume, values.volumeIsRootFileSystem == false,
              values.volumeIsInternal == false, values.volumeIsEjectable == true, values.volumeIsLocal == true
        else { throw FileActionError.unavailable }
        return volume
    }

    @MainActor
    static func chooseOutputFolder() async -> URL? {
        await chooseFolder(prompt: tr("Save here", "Salvar aqui", "Guardar aquí"), canCreateDirectories: true)
    }

    @MainActor
    static func chooseFolder(prompt: String, canCreateDirectories: Bool) async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = canCreateDirectories
        panel.prompt = prompt
        if !canCreateDirectories {
            panel.directoryURL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { return continuation.resume(returning: nil) }
                let completion: (NSApplication.ModalResponse) -> Void = { response in
                    continuation.resume(returning: response == .OK ? panel.url : nil)
                }
                if let window = NSApp.keyWindow {
                    panel.beginSheetModal(for: window, completionHandler: completion)
                } else {
                    panel.begin(completionHandler: completion)
                }
            }
        } onCancel: {
            Task { @MainActor in panel.cancel(nil) }
        }
    }
}
