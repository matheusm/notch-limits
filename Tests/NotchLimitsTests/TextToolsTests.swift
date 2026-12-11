import Foundation
import Testing
@testable import NotchLimits

@MainActor
@Suite("Text tools")
struct TextToolsTests {
    @Test func rewriteKeepsSourceAndMakesTheProposalEditable() async throws {
        var received = ""
        let model = makeModel {
            received = $0
            return $1 == .shorten ? "Review tomorrow." : ""
        }
        model.source = "  Let's plan to review it tomorrow.  "
        let work = try #require(model.rewrite(.shorten))
        await work.value
        #expect(received == "Let's plan to review it tomorrow.")
        #expect(model.source == "  Let's plan to review it tomorrow.  ")
        #expect(model.result == "Review tomorrow.")
        model.result = "Review on Tuesday."
        #expect(model.result == "Review on Tuesday.")
    }

    @Test func rejectedOrFailedRewritesPreserveThePreviousResult() async throws {
        let model = makeModel { _, _ in throw FixtureError.failed }
        model.result = "Keep this draft"
        #expect(model.rewrite(.polish) == nil)
        model.source = String(repeating: "x", count: TextRewrite.inputLimit + 1)
        #expect(model.rewrite(.polish) == nil)
        model.source = "Try a rewrite"
        let work = try #require(model.rewrite(.polish))
        await work.value
        #expect(model.result == "Keep this draft")
        #expect(model.rewriteError != nil)
    }

    @Test func cancellationIgnoresALateRewrite() async throws {
        let started = Gate()
        let gate = Gate()
        let model = makeModel { _, _ in
            started.open()
            await gate.wait()
            return "Late"
        }
        model.source = "Original"
        let work = try #require(model.rewrite(.polish))
        await started.wait()
        model.cancelRewrite()
        gate.open()
        await work.value
        #expect(model.result.isEmpty)
        #expect(!model.isRewriting)
    }

    @Test func unavailableModelNeverRuns() {
        let model = TextToolsSession(
            rewriteAvailable: { false },
            generate: { _, _ in
                Issue.record("An unavailable model must not receive source text")
                return ""
            },
            speech: TextSpeechFixture().client
        )
        model.source = "A valid source"
        #expect(model.rewrite(.polish) == nil)
        #expect(!model.isRewriting)
    }

    @Test func permissionsAndLocaleGateStart() async throws {
        let speech = TextSpeechFixture()
        let model = makeModel(speech: speech)
        model.selectLocale("es_ES")
        model.startDictation()
        #expect(speech.started.isEmpty)
        #expect(speech.permissionRequests == 0)
        let work = try #require(model.requestPermissions())
        await work.value
        #expect(speech.permissionRequests == 1)
        #expect(speech.started.isEmpty)
        model.startDictation()
        #expect(speech.started.isEmpty)
        model.selectLocale("en_US")
        model.startDictation()
        #expect(speech.started == ["en_US"])
        model.interruptDictation()
    }

    @Test func stopFinalizesOnceAndForegroundLossDiscardsLateCallbacks() {
        let speech = TextSpeechFixture(access: .authorized)
        let model = makeModel(speech: speech)
        model.source = "Agenda"
        model.startDictation()
        speech.send(.transcript("review", final: false))
        #expect(model.source == "Agenda")
        model.stopDictation()
        #expect(speech.stops == 1)
        speech.send(.transcript("Review the release.", final: true))
        #expect(model.source == "Agenda\nReview the release.")
        #expect(model.dictationPhase == .idle)

        let previousCallback = speech.callback
        model.startDictation()
        previousCallback?(.transcript("Stale", final: true))
        #expect(model.dictationPhase == .recording)
        speech.send(.transcript("Notes", final: false))
        model.interruptDictation()
        #expect(model.source == "Agenda\nReview the release.\nNotes")
        previousCallback?(.transcript("Stale", final: true))
        #expect(model.source == "Agenda\nReview the release.\nNotes")
        #expect(speech.cancels == 2)
    }

    private func makeModel(
        speech: TextSpeechFixture = TextSpeechFixture(),
        rewrite: @escaping (String, TextRewrite) async throws -> String = { text, _ in text }
    ) -> TextToolsSession {
        TextToolsSession(rewriteAvailable: { true }, generate: rewrite, speech: speech.client, preferredLocale: "en_US")
    }

    private enum FixtureError: Error {
        case failed
    }
}

@MainActor
final class TextSpeechFixture {
    var access: TextDictation.Access
    var permissionRequests = 0
    var started: [String] = []
    var stops = 0
    var cancels = 0
    var callback: ((TextDictation.Event) -> Void)?

    nonisolated init(access: TextDictation.Access = .needsPermission) { self.access = access }

    var client: TextDictation {
        TextDictation(
            locales: ["en_US", "es_ES"],
            access: { self.access },
            supportsLocale: { $0 == "en_US" },
            requestPermissions: {
                self.permissionRequests += 1
                self.access = .authorized
            },
            start: {
                self.started.append($0)
                self.callback = $1
            },
            stop: { self.stops += 1 },
            cancel: { self.cancels += 1 }
        )
    }

    func send(_ event: TextDictation.Event) { callback?(event) }
}
