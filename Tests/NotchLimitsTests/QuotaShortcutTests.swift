import Testing
@testable import NotchLimits

@MainActor
@Suite("Quota keyboard shortcut")
struct QuotaShortcutTests {
    @Test func optInRegistersAndRoutesUntilDisabled() throws {
        let system = FakeShortcut()
        var saved: [Bool] = []
        var routed = 0
        let shortcut = QuotaShortcut(register: system.register, save: { saved.append($0) })
        shortcut.onPress = { routed += 1 }

        #expect(!shortcut.isOn)
        #expect(system.attempts == 0)
        shortcut.setOn(true)
        shortcut.setOn(true)
        #expect(shortcut.isOn)
        #expect(system.attempts == 1)
        #expect(saved == [true])
        let press = try #require(system.press)
        press()
        #expect(routed == 1)

        shortcut.setOn(false)
        #expect(!shortcut.isOn)
        #expect(system.press == nil)
        #expect(saved == [true, false])
        press()
        #expect(routed == 1)
    }

    @Test func conflictLeavesPreferenceOffAndCanBeRetried() {
        let system = FakeShortcut()
        system.conflict = true
        var saved: [Bool] = []
        let shortcut = QuotaShortcut(register: system.register, save: { saved.append($0) })

        shortcut.setOn(true)
        #expect(!shortcut.isOn)
        #expect(shortcut.failure == .inUse)
        #expect(saved == [false])
        #expect(system.press == nil)

        system.conflict = false
        shortcut.setOn(true)
        #expect(shortcut.isOn)
        #expect(shortcut.failure == nil)
        #expect(saved == [false, true])
    }

    @Test func systemShortcutConflictRequiresAnEnabledExactMatch() {
        let entries: [[String: Any]] = [
            ["kHISymbolicHotKeyCode": 32, "kHISymbolicHotKeyModifiers": 6400, "kHISymbolicHotKeyEnabled": false],
            ["kHISymbolicHotKeyCode": 32, "kHISymbolicHotKeyModifiers": 768, "kHISymbolicHotKeyEnabled": true],
            ["kHISymbolicHotKeyCode": 20, "kHISymbolicHotKeyModifiers": 6400, "kHISymbolicHotKeyEnabled": true],
        ]
        #expect(!hasSymbolicHotKey(entries, code: 32, modifiers: 6400))
        #expect(hasSymbolicHotKey(entries, code: 20, modifiers: 6400))
    }

    @Test func changingAnEnabledShortcutKeepsThePreviousKeyWhenTheNewKeyIsBusy() throws {
        let system = FakeShortcut()
        var saved: [QuotaShortcutKey] = []
        let shortcut = QuotaShortcut(register: system.register, saveKey: { saved.append($0) })
        var presses = 0
        shortcut.onPress = { presses += 1 }
        shortcut.setOn(true)
        let originalPress = try #require(system.press)
        system.conflict = true
        shortcut.select(.letterJ)
        #expect(shortcut.isOn && shortcut.key == .letterU)
        #expect(shortcut.failure == .inUse && saved.isEmpty)
        originalPress()
        #expect(presses == 1)

        system.conflict = false
        shortcut.select(.letterJ)
        #expect(shortcut.isOn && shortcut.key == .letterJ)
        #expect(shortcut.failure == nil && saved == [.letterJ])
        #expect(system.press == nil)
        originalPress()
        system.actions[.letterJ]?()
        #expect(presses == 2)
    }

    @Test func choosingWhileOffSavesTheKeyWithoutRegisteringIt() {
        let system = FakeShortcut()
        var saved: [QuotaShortcutKey] = []
        let shortcut = QuotaShortcut(register: system.register, saveKey: { saved.append($0) })
        shortcut.select(.letterK)
        #expect(system.attempts == 0 && saved == [.letterK])
        shortcut.setOn(true)
        #expect(system.actions[.letterK] != nil && system.press == nil)
    }

    @Test func panelRoutingCollapsesNotchBeforeOpeningAndAvoidsDuplicates() {
        var events: [String] = []
        func toggle(isOpen: Bool, menuBarOpen: Bool) {
            QuotaPanel.toggle(
                isOpen: isOpen,
                menuBarOpen: menuBarOpen,
                close: { events.append("close") },
                collapseNotch: { events.append("collapse notch") },
                open: { events.append("open") }
            )
        }

        toggle(isOpen: false, menuBarOpen: true)
        #expect(events.isEmpty)
        toggle(isOpen: false, menuBarOpen: false)
        #expect(events == ["collapse notch", "open"])
        toggle(isOpen: true, menuBarOpen: false)
        #expect(events == ["collapse notch", "open", "close"])
    }

    @Test func settingsCommandOpensWithoutGlobalRegistrationAndCollapsesTheNotchFirst() {
        var events: [String] = []
        QuotaPanel.openFromSettings(isOpen: false, collapseNotch: { events.append("collapse notch") }, open: { events.append("open") })
        QuotaPanel.openFromSettings(isOpen: true, collapseNotch: { events.append("collapse again") }, open: { events.append("reopen") })
        #expect(events == ["collapse notch", "open"])
    }
}

@MainActor
private final class FakeShortcut {
    var actions: [QuotaShortcutKey: () -> Void] = [:]
    var press: (() -> Void)? { actions[.letterU] }
    var attempts = 0
    var conflict = false

    func register(_ key: QuotaShortcutKey, _ action: @escaping () -> Void) -> Result<() -> Void, QuotaShortcut.Failure> {
        attempts += 1
        guard !conflict else { return .failure(.inUse) }
        actions[key] = action
        return .success { self.actions[key] = nil }
    }
}
