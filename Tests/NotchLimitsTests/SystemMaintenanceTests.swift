import Foundation
import Testing
import UserNotifications
@testable import NotchLimits

struct SystemMaintenanceTests {
    @MainActor @Test func inboxBatteryWorksWhenBannerPermissionIsDenied() async {
        var events: [SystemChargeAlert] = []
        let alerts = SystemChargeAlerts(
            charge: { 0.2 },
            post: { _ in Issue.record("Banner is denied") },
            authorization: { .denied },
            request: { Issue.record("Unexpected prompt") },
            inboxEnabled: { true },
            emit: { _, alert in events.append(alert) }
        )
        await alerts.refreshPermission()
        alerts.arm(.low)
        alerts.reconcile()
        #expect(alerts.armed == nil)
        #expect(events == [.low])
    }

    @MainActor @Test func batteryObservesOnlyWhileArmedAndRejectsOldCallbacks() async {
        var charge = 0.5
        var reads = 0
        var canceled = 0
        var events: [SystemChargeAlert] = []
        var callbacks: [@MainActor () -> Void] = []
        let alerts = SystemChargeAlerts(
            charge: { reads += 1; return charge },
            post: { _ in Issue.record("Banner is denied") },
            authorization: { .denied },
            inboxEnabled: { true },
            emit: { _, alert in events.append(alert) },
            subscribe: { callback in
                callbacks.append(callback)
                return { canceled += 1 }
            }
        )
        await alerts.refreshPermission()
        alerts.reconcile()
        #expect(reads == 0)
        alerts.arm(.low)
        #expect(reads == 2)
        alerts.arm(.high)
        #expect(reads == 4)
        charge = 0.8
        callbacks[0]()
        #expect(events.isEmpty)
        #expect(reads == 4)
        alerts.reconcile()
        callbacks[1]()
        #expect(events == [.high])
        #expect(reads == 5)
        #expect(canceled == 2)
    }

    @MainActor @Test func batteryReportsMissingReadOrSubscriptionAndStopsWhenInboxIsDisabled() {
        var enabled = true
        var charge: Double?
        var subscriptions = 0
        let alerts = SystemChargeAlerts(
            charge: { charge },
            post: { _ in Issue.record("No banner channel") },
            inboxEnabled: { enabled },
            subscribe: { _ in
                subscriptions += 1
                return subscriptions == 1 ? nil : {}
            }
        )
        alerts.arm(.low)
        #expect(alerts.failure == .battery)
        #expect(subscriptions == 0)
        charge = 0.5
        alerts.arm(.low)
        #expect(alerts.failure == .observation)
        #expect(alerts.armed == nil)
        alerts.arm(.low)
        #expect(alerts.armed == .low)
        enabled = false
        alerts.refreshInboxAvailability()
        #expect(alerts.armed == nil)
        #expect(!alerts.inboxAvailable)
    }
    @Test func releaseCheckComparesNumericComponentsAndRejectsUnsupportedTags() throws {
        #expect(try SystemReleaseCheck.result(installed: "1.9.2", latest: "v1.10.0") == .available("v1.10.0"))
        #expect(try SystemReleaseCheck.result(installed: "2.0.0", latest: "v1.10.0") == .current("v1.10.0"))
        #expect(try SystemReleaseCheck.result(installed: nil, latest: "v1.10.0") == .unknownInstalled("v1.10.0"))
        #expect(throws: SystemReleaseCheck.Failure.self) {
            try SystemReleaseCheck.result(installed: "1.0.0", latest: "v2.0.0-beta1")
        }
    }

    @Test func releaseLookupMakesOnlyThePublicMetadataRequest() async throws {
        let result = try await SystemReleaseCheck.fetch(installed: "1.0.0") { request in
            #expect(request.url?.host == "api.github.com")
            #expect(request.url?.path == "/repos/matheusm/notch-limits/releases/latest")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(#"{"tag_name":"v1.2.0"}"#.utf8), response)
        }
        #expect(result == .available("v1.2.0"))
    }

    @MainActor @Test func chargeAlertsRequestPermissionSeparatelyAndStopAfterTheFirstNotice() async {
        var permission = UNAuthorizationStatus.notDetermined
        var requested = 0
        let (notices, delivered) = AsyncStream<Notice>.makeStream()
        let alerts = SystemChargeAlerts(
            charge: { 0.85 },
            post: { delivered.yield($0) },
            authorization: { permission },
            request: {
                requested += 1
                permission = .authorized
            },
            subscribe: { _ in {} }
        )
        await alerts.refreshPermission()
        alerts.arm(.high)
        #expect(requested == 0)
        #expect(alerts.armed == nil)
        await alerts.requestPermission()
        #expect(requested == 1)
        alerts.arm(.high)
        let timeout = Task {
            try? await Task.sleep(for: .seconds(2))
            delivered.finish()
        }
        defer { timeout.cancel() }
        var received = notices.makeAsyncIterator()
        #expect(await received.next()?.id == "mac-battery-threshold")
        #expect(alerts.armed == nil)
        alerts.arm(.low)
        #expect(alerts.armed == .low)
        alerts.stop()
        #expect(alerts.armed == nil)
    }

    @Test func readsOnlyModeOfSelectedFixture() throws {
        let dir = TempDir()
        let file = URL(fileURLWithPath: dir.write("notes", "untouched"))
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
        #expect(try SystemFileMode(url: file).permissions == "0640")
        #expect(try String(contentsOf: file, encoding: .utf8) == "untouched")
    }

    @Test func onlyAcceptsTopLevelAppInAnAllowedApplicationsDirectory() throws {
        let dir = TempDir()
        let apps = URL(fileURLWithPath: dir.path).appendingPathComponent("Applications", isDirectory: true)
        let selected = apps.appendingPathComponent("Example.app", isDirectory: true)
        try FileManager.default.createDirectory(
            at: selected.appendingPathComponent("Contents", isDirectory: true), withIntermediateDirectories: true
        )
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "test.example", "CFBundlePackageType": "APPL"], format: .xml, options: 0
        )
        try plist.write(to: selected.appendingPathComponent("Contents/Info.plist"))
        let alias = apps.appendingPathComponent("Alias.app")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: selected)
        let review = try #require(SystemAppRemoval.candidate(selected, in: [apps], own: nil, running: []))
        #expect(review.url == selected)
        #expect(SystemAppRemoval.candidate(selected, in: [apps], own: selected, running: []) == nil)
        #expect(SystemAppRemoval.candidate(selected, in: [apps], own: nil, running: [selected]) == nil)
        #expect(SystemAppRemoval.candidate(alias, in: [apps], own: nil, running: []) == nil)
        #expect(SystemAppRemoval.candidate(selected, in: [], own: nil, running: []) == nil)
        let moved = apps.appendingPathComponent("Other.app", isDirectory: true)
        try FileManager.default.moveItem(at: selected, to: moved)
        try FileManager.default.copyItem(at: moved, to: selected)
        let replacement = try #require(SystemAppRemoval.candidate(selected, in: [apps], own: nil, running: []))
        #expect(replacement != review)
    }
}
