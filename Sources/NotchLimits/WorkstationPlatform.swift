import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum WorkstationPlatform {
    static func applications(in folders: [URL]) -> [WorkstationAction] {
        let manager = FileManager.default
        var found: [String: WorkstationAction] = [:]
        for folder in folders {
            guard let entries = manager.enumerator(
                at: folder, includingPropertiesForKeys: [.localizedNameKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in entries {
                if let app = WorkstationAction.application(url) { found[app.id] = app }
            }
        }
        return Array(found.values)
    }

    static func installedApplications() -> [WorkstationAction] {
        applications(in: [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        ])
    }

    @MainActor
    static func chooseApplication(completion: @escaping (WorkstationAction?) -> Void) {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.begin { response in
            if response == .OK { completion(picker.url.flatMap(WorkstationAction.application)) }
        }
    }

    @MainActor
    static func run(_ action: WorkstationAction) async -> String? {
        switch action.kind {
        case .app:
            let url = URL(fileURLWithPath: action.value)
            guard WorkstationAction.application(url) != nil else {
                return tr("Application unavailable.", "Aplicativo indisponível.", "Aplicación no disponible.")
            }
            return await openApplication(url)
        case .snippet:
            return copy(action.value) ? nil : tr("Could not copy text.", "Não foi possível copiar.", "No se pudo copiar.")
        case .shortcut, .home:
            return openURL(WorkstationRoute.shortcut(action.value))
        }
    }

    @MainActor
    static func openSystemApp(_ bundleID: String) async -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return tr("Application unavailable.", "Aplicativo indisponível.", "Aplicación no disponible.")
        }
        return await openApplication(url)
    }

    @MainActor
    private static func openApplication(_ url: URL) async -> String? {
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return nil
        } catch {
            return tr("Could not open the application.", "Não foi possível abrir o aplicativo.", "No se pudo abrir la aplicación.")
        }
    }

    @MainActor
    static func openURL(_ url: URL?) -> String? {
        guard let url, NSWorkspace.shared.open(url) else {
            return tr("Could not open the link.", "Não foi possível abrir o link.", "No se pudo abrir el enlace.")
        }
        return nil
    }

    static func copy(_ text: String) -> Bool { ClipboardPasteboard.system.writeText(text) }

    static func hex(_ color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        let channels = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
        return "#" + channels.map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}

@MainActor
final class WorkstationWindow {
    static let shared = WorkstationWindow()
    private var window: NSWindow?

    func show(defaults: UserDefaults, beforeOpening: () -> Void, initialError: String? = nil) {
        let previous = NSWorkspace.shared.frontmostApplication
        beforeOpening()
        QuotaPanel.shared.dismiss()
        // Um painel existente conserva o alvo ao ganhar foco de novo.
        if window?.isVisible != true || previous?.processIdentifier != ProcessInfo.processInfo.processIdentifier
            || initialError != nil {
            let target = previous?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : previous
            window?.close()
            let available = (NSScreen.main?.visibleFrame.height ?? 720) - 80
            let view = WorkstationPalette(defaults: defaults, target: target, height: min(470, available), initialError: initialError)
            let newWindow = Self.makeWindow(view)
            newWindow.center()
            window = newWindow
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func dismiss() { window?.close() }

    static func makeWindow(_ view: WorkstationPalette) -> NSWindow {
        let host = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable]
        window.title = WorkstationCommand.paletteTitle
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.setContentSize(host.view.fittingSize)
        return window
    }
}
