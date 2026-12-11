import AVFoundation
import ImageIO
import UniformTypeIdentifiers

extension FileActions {
    static func exportVideoGIF(_ source: URL, to destination: URL) async throws {
        try checkRegularFile(source)
        guard ["mov", "mp4", "m4v"].contains(source.pathExtension.lowercased()) else { throw FileActionError.invalidInput }
        let asset = AVURLAsset(url: source, options: [
            AVURLAssetReferenceRestrictionsKey: NSNumber(value: AVAssetReferenceRestrictions.forbidAll.rawValue),
        ])
        let duration = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let data = try await videoGIF(duration: duration) { seconds in
            try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        }
        try save(data, to: destination)
    }

    static func videoGIF(duration: Double, imageAt: (Double) async throws -> CGImage) async throws -> Data {
        guard duration.isFinite, duration > 0 else { throw FileActionError.invalidInput }
        let clip = min(duration, 10)
        let samples = max(1, Int((clip * 8).rounded(.up)))
        let interval = clip / Double(samples)
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, samples, nil) else {
            throw FileActionError.output
        }
        CGImageDestinationSetProperties(writer, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let timing = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: interval]] as CFDictionary
        for index in 0..<samples {
            try Task.checkCancellation()
            let image = try await imageAt(Double(index) * interval)
            CGImageDestinationAddImage(writer, image, timing)
        }
        guard CGImageDestinationFinalize(writer) else { throw FileActionError.output }
        return data as Data
    }
}
