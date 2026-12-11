import Carbon
import SwiftUI

enum QuotaShortcutKey: String, CaseIterable {
    case letterU = "U", letterJ = "J", letterK = "K"

    var chord: String { "⌃⌥⌘\(rawValue)" }

    var spokenChord: String {
        tr("Control Option Command \(rawValue)", "Control Option Command \(rawValue)", "Control Opción Comando \(rawValue)")
    }

    fileprivate var code: UInt32 {
        switch self {
        case .letterU: UInt32(kVK_ANSI_U)
        case .letterJ: UInt32(kVK_ANSI_J)
        case .letterK: UInt32(kVK_ANSI_K)
        }
    }
}

@MainActor
final class QuotaShortcut: ObservableObject {
    static let preferenceKey = "quotaShortcut"
    private static let keyPreference = "quotaShortcutKey"
    static let shared = QuotaShortcut(
        key: UserDefaults.standard.string(forKey: keyPreference).flatMap(QuotaShortcutKey.init(rawValue:)) ?? .letterU,
        register: registerQuotaHotKey,
        saveKey: { UserDefaults.standard.set($0.rawValue, forKey: keyPreference) },
        save: { UserDefaults.standard.set($0, forKey: preferenceKey) }
    )

    enum Failure: Error {
        case inUse
        case unavailable
    }

    typealias Register = (QuotaShortcutKey, @escaping () -> Void) -> Result<() -> Void, Failure>

    @Published private(set) var isOn = false
    @Published private(set) var failure: Failure?
    @Published private(set) var key: QuotaShortcutKey
    var onPress: () -> Void = {}
    var openFromSettings: () -> Void = {}
    private let register: Register
    private let saveKey: (QuotaShortcutKey) -> Void
    private let save: (Bool) -> Void
    private var unregister: (() -> Void)?

    init(
        key: QuotaShortcutKey = .letterU,
        register: @escaping Register = { _, _ in .failure(.unavailable) },
        saveKey: @escaping (QuotaShortcutKey) -> Void = { _ in },
        save: @escaping (Bool) -> Void = { _ in }
    ) {
        self.key = key
        self.register = register
        self.saveKey = saveKey
        self.save = save
    }

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        if on {
            switch registration(for: key) {
            case .success(let cancel):
                unregister = cancel
                failure = nil
                isOn = true
            case .failure(let error):
                failure = error
            }
        } else {
            unregister?()
            unregister = nil
            isOn = false
            failure = nil
        }
        save(isOn)
    }

    func select(_ next: QuotaShortcutKey) {
        guard next != key else { return }
        if isOn {
            switch registration(for: next) {
            case .success(let cancel):
                unregister?()
                unregister = cancel
            case .failure(let error):
                failure = error
                return
            }
        }
        failure = nil
        key = next
        saveKey(next)
    }

    private func registration(for key: QuotaShortcutKey) -> Result<() -> Void, Failure> {
        register(key) { [weak self] in
            guard let self, isOn, self.key == key else { return }
            onPress()
        }
    }
}

private final class HotKeyAction {
    let id: EventHotKeyID
    let invoke: () -> Void

    init(id: EventHotKeyID, invoke: @escaping () -> Void) {
        self.id = id
        self.invoke = invoke
    }
}

@MainActor
private func registerQuotaHotKey(_ key: QuotaShortcutKey, _ action: @escaping () -> Void) -> Result<() -> Void, QuotaShortcut.Failure> {
    let target = GetApplicationEventTarget()
    var hotKey: EventHotKeyRef?
    let code = key.code
    let modifiers = UInt32(controlKey | optionKey | cmdKey)
    if systemClaimsHotKey(code: code, modifiers: modifiers) { return .failure(.inUse) }
    let id = EventHotKeyID(signature: 0x4E4C_5154, id: code + 1)  // NLQT
    let status = RegisterEventHotKey(code, modifiers, id, target, UInt32(kEventHotKeyExclusive), &hotKey)
    guard status == noErr, let hotKey else {
        return .failure(status == eventHotKeyExistsErr ? .inUse : .unavailable)
    }

    let callback = HotKeyAction(id: id, invoke: action)
    // No soltar, segurar a tecla não alterna o painel repetidamente.
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
    var handler: EventHandlerRef?
    let installed = InstallEventHandler(
        target,
        { _, event, context in
            var id = EventHotKeyID()
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let callback = Unmanaged<HotKeyAction>.fromOpaque(context).takeUnretainedValue()
            guard GetEventParameter(
                      event,
                      EventParamName(kEventParamDirectObject),
                      EventParamType(typeEventHotKeyID),
                      nil,
                      MemoryLayout<EventHotKeyID>.size,
                      nil,
                      &id
                  ) == noErr,
                  id.signature == callback.id.signature, id.id == callback.id.id
            else { return OSStatus(eventNotHandledErr) }
            callback.invoke()
            return noErr
        },
        1,
        &spec,
        Unmanaged.passUnretained(callback).toOpaque(),
        &handler
    )
    guard installed == noErr, let handler else {
        UnregisterEventHotKey(hotKey)
        return .failure(.unavailable)
    }
    return .success {
        withExtendedLifetime(callback) {
            RemoveEventHandler(handler)
            UnregisterEventHotKey(hotKey)
        }
    }
}

@MainActor
private func systemClaimsHotKey(code: UInt32, modifiers: UInt32) -> Bool {
    // shortcut: o Carbon não lista atalhos locais ou compartilhados; reavaliar se o macOS expuser essa API.
    var array: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&array) == noErr,
          let entries = array?.takeRetainedValue() as? [[String: Any]]
    else { return false }
    return hasSymbolicHotKey(entries, code: code, modifiers: modifiers)
}

func hasSymbolicHotKey(_ entries: [[String: Any]], code: UInt32, modifiers: UInt32) -> Bool {
    entries.contains {
        $0["kHISymbolicHotKeyEnabled"] as? Bool == true
            && $0["kHISymbolicHotKeyCode"] as? Int == Int(code)
            && $0["kHISymbolicHotKeyModifiers"] as? Int == Int(modifiers)
    }
}
