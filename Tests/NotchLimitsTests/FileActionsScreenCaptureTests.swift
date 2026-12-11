import CoreGraphics
import Foundation
import ScreenCaptureKit
import Testing
@testable import NotchLimits

@Suite struct FileActionsScreenCaptureTests {
    @Test func stitchesOnlyNewRowsInDisplayOrder() throws {
        var stitch = ScrollingCapture()
        try stitch.append(image(Array(0..<64)))
        try stitch.append(image(Array(23..<87)))
        try stitch.append(image(Array(51..<115)))
        let result = try stitch.render()
        #expect(result.height == 115)
        #expect(ScrollingCapture.signatures(result) == ScrollingCapture.signatures(image(Array(0..<115))))
    }

    @Test func rejectsDuplicateReverseGapAndAmbiguousFramesWithoutLosingAcceptedRows() throws {
        var stitch = ScrollingCapture()
        try stitch.append(image(Array(23..<87)))
        #expect(throws: ScrollingCaptureError.overlap) { try stitch.append(image(Array(23..<87))) }
        #expect(throws: ScrollingCaptureError.overlap) { try stitch.append(image(Array(0..<64))) }
        #expect(throws: ScrollingCaptureError.overlap) { try stitch.append(image(Array(65..<129))) }
        #expect(throws: ScrollingCaptureError.overlap) { try stitch.append(image(Array(50..<114), width: 31)) }
        #expect(stitch.count == 1)
        try stitch.append(image(Array(50..<114)))
        #expect(try stitch.render().height == 91)

        var repeatPattern = ScrollingCapture()
        try repeatPattern.append(image((0..<64).map { $0 % 3 }))
        #expect(throws: ScrollingCaptureError.overlap) {
            try repeatPattern.append(image((1...64).map { $0 % 3 }))
        }
    }

    @Test func capsTheNumberOfAcceptedFrames() throws {
        var stitch = ScrollingCapture()
        for index in 0..<ScrollingCapture.maximumFrames {
            let start = index * 10
            try stitch.append(image(Array(start..<(start + 64))))
        }
        #expect(throws: ScrollingCaptureError.limit) { try stitch.append(image(Array(120..<184))) }
        #expect(stitch.count == ScrollingCapture.maximumFrames)
    }

    @Test func capsTheOutputHeightWithoutLosingAcceptedRows() throws {
        var stitch = ScrollingCapture()
        for index in 0..<9 {
            let start = index * 1_160
            try stitch.append(image(Array(start..<(start + 1_600))))
        }
        #expect(throws: ScrollingCaptureError.limit) { try stitch.append(image(Array(10_440..<12_040))) }
        #expect(stitch.count == 9)
        #expect(try stitch.render().height == 10_880)
    }

    @Test func rejectsRegionsThatCannotBeStitchedAtNativeResolution() {
        var stitch = ScrollingCapture()
        #expect(throws: ScrollingCaptureError.region) { try stitch.append(image(Array(0..<32))) }
        #expect(throws: ScrollingCaptureError.region) { try stitch.append(image(Array(0..<64), width: 1_601)) }
        #expect(throws: (any Error).self) { try stitch.render() }
    }

    @Test func aDestinationCreatedDuringRecordingIsPreserved() throws {
        let folder = TempDir()
        let destination = URL(fileURLWithPath: folder.path).appendingPathComponent("Recording.mp4")
        let recording = try FileActionOutput(destination: destination)
        try Data("staged".utf8).write(to: recording.staged)
        try Data("existing".utf8).write(to: destination)
        #expect(throws: (any Error).self) { try recording.publish() }
        recording.removeStaging()
        #expect(try Data(contentsOf: destination) == Data("existing".utf8))
        #expect(!FileManager.default.fileExists(atPath: recording.staged.deletingLastPathComponent().path))
    }

    @available(macOS 15.0, *)
    @Test func recordingConfigurationHasNoAudioAndCapsResolutionAndFrameRate() {
        let config = FileActionsRecording.configuration(for: CGSize(width: 5_120, height: 2_880))
        #expect(!config.capturesAudio)
        #expect(!config.captureMicrophone)
        #expect(config.width == 1_920)
        #expect(config.height == 1_080)
        #expect(config.minimumFrameInterval.seconds == 1.0 / 30)
    }

    private func image(_ rows: [Int], width: Int = 32) -> CGImage {
        let bitmap = CGContext(
            data: nil,
            width: width,
            height: rows.count,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        for (index, row) in rows.enumerated() {
            bitmap.setFillColor(red: CGFloat(row % 251) / 255, green: CGFloat(row / 251 % 251) / 255, blue: 0.5, alpha: 1)
            bitmap.fill(CGRect(x: 0, y: rows.count - index - 1, width: width, height: 1))
        }
        return bitmap.makeImage()!
    }
}
