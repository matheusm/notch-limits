import AppKit
import AVFoundation
import ScreenCaptureKit

@available(macOS 15.0, *)
final class FileActionsRecording: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    private enum Event { case started, stop, finished }
    private let events = AsyncThrowingStream<Event, Error>.makeStream()

    static func configuration(for size: CGSize) -> SCStreamConfiguration {
        let longest = max(size.width, size.height)
        let scale = min(1, 1_920 / max(1, longest))
        let config = SCStreamConfiguration()
        config.width = max(2, Int(size.width * scale) / 2 * 2)
        config.height = max(2, Int(size.height * scale) / 2 * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.capturesAudio = false
        config.captureMicrophone = false
        return config
    }

    @MainActor
    func record(filter: SCContentFilter, to destination: URL, onStart: () -> Void, onStop: () -> Void) async throws {
        try Task.checkCancellation()
        let staged = try FileActionOutput(destination: destination)
        defer { staged.removeStaging() }
        let scale = CGFloat(filter.pointPixelScale)
        let size = CGSize(width: filter.contentRect.width * scale, height: filter.contentRect.height * scale)
        let stream = SCStream(filter: filter, configuration: Self.configuration(for: size), delegate: self)
        let config = SCRecordingOutputConfiguration()
        config.outputURL = staged.staged
        config.outputFileType = .mp4
        let output = SCRecordingOutput(configuration: config, delegate: self)
        try stream.addRecordingOutput(output)
        try await capture(stream, onStart: onStart, onStop: onStop)
        try Task.checkCancellation()
        try staged.publish()
    }

    func stop() { events.continuation.yield(.stop) }

    @MainActor
    private func capture(_ stream: SCStream, onStart: () -> Void, onStop: () -> Void) async throws {
        let startup = Task {
            do {
                try await stream.startCapture()
                if Task.isCancelled { stop(stream) }
            } catch {
                events.continuation.finish(throwing: error)
            }
        }
        let deadline = Task {
            try await Task.sleep(for: .seconds(FileActionsCaptureSession.videoSeconds))
            stop()
        }
        var finalization: Task<Void, Error>?
        var stopping = false
        var finished = false
        defer {
            startup.cancel()
            deadline.cancel()
            finalization?.cancel()
            events.continuation.finish()
            if !finished { stop(stream) }
        }
        for try await event in events.stream {
            switch event {
            case .started:
                if !stopping { onStart() }
            case .stop:
                guard !stopping else { continue }
                stopping = true
                onStop()
                finalization = Task {
                    try await Task.sleep(for: .seconds(15))
                    events.continuation.finish(throwing: FileActionError.output)
                }
                stop(stream)
            case .finished:
                // O delegate confirma que o MP4 foi finalizado antes da publicação.
                finished = stopping
                return
            }
        }
        throw CancellationError()
    }

    private func stop(_ stream: SCStream) {
        stream.stopCapture { [continuation = events.continuation] error in
            if let error { continuation.finish(throwing: error) }
        }
    }

    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        events.continuation.yield(.started)
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        events.continuation.yield(.finished)
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        events.continuation.finish(throwing: error)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        events.continuation.finish(throwing: error)
    }
}
