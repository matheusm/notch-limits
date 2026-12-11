import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

extension FileActions {
    static func image(at source: URL, maxDimension: Int = 8192) throws -> CGImage {
        guard let reader = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(reader, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxDimension,
              ] as CFDictionary)
        else { throw FileActionError.invalidInput }
        return image
    }

    static func imageData(_ sources: [URL], type: UTType, quality: Double = 0.85, maxDimension: Int = 8192) throws -> Data {
        let data = NSMutableData()
        guard let first = sources.first,
              let writer = CGImageDestinationCreateWithData(data, type.identifier as CFString, sources.count, nil)
        else { throw FileActionError.invalidInput }

        if type == .gif {
            CGImageDestinationSetProperties(writer, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        }

        let reference = try image(at: first, maxDimension: maxDimension)
        for (index, url) in sources.enumerated() {
            let frame = index == 0 ? reference : try image(at: url, maxDimension: maxDimension)
            guard frame.width == reference.width, frame.height == reference.height else {
                throw FileActionError.invalidInput
            }
            let options: [CFString: Any] = type == .gif
                ? [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.35]]
                : [kCGImageDestinationLossyCompressionQuality: quality]
            CGImageDestinationAddImage(writer, frame, options as CFDictionary)
        }

        guard CGImageDestinationFinalize(writer) else { throw FileActionError.output }
        return data as Data
    }

    static func recognize(_ source: URL, qr: Bool) throws -> String {
        let handler = VNImageRequestHandler(cgImage: try image(at: source), options: [:])
        if qr {
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try handler.perform([request])
            return (request.results ?? []).compactMap(\.payloadStringValue).joined(separator: "\n")
        }
        let request = VNRecognizeTextRequest()
        request.automaticallyDetectsLanguage = true
        try handler.perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    static func mergePDFs(_ sources: [URL]) throws -> Data {
        let inputs = try sources.map { url in
            guard let document = PDFDocument(url: url), !document.isEncrypted, document.pageCount > 0 else {
                throw FileActionError.invalidInput
            }
            return document
        }
        let output = PDFDocument()
        return try withExtendedLifetime(inputs) {
            for document in inputs {
                for index in 0..<document.pageCount {
                    guard let page = document.page(at: index) else { throw FileActionError.invalidInput }
                    output.insert(page, at: output.pageCount)
                }
            }
            guard let data = output.dataRepresentation() else { throw FileActionError.output }
            return data
        }
    }
}
