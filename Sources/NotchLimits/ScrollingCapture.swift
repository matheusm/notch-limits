import CoreGraphics
import Foundation

enum ScrollingCaptureError: LocalizedError {
    case region, overlap, limit

    var errorDescription: String? {
        switch self {
        case .region:
            let edge = ScrollingCapture.maximumEdge
            let height = ScrollingCapture.minimumHeight
            return tr(
                "Select an area up to \(edge) pixels per side and at least \(height) pixels tall.",
                "Selecione uma área de até \(edge) pixels por lado e com pelo menos \(height) pixels de altura.",
                "Selecciona un área de hasta \(edge) píxeles por lado y al menos \(height) píxeles de alto."
            )
        case .overlap:
            return tr(
                "No clear overlap. Scroll down less, let the view settle, then try again.",
                "Sobreposição indefinida. Role menos para baixo, espere a tela parar e tente de novo.",
                "No hay un solapamiento claro. Baja menos, espera a que la vista se estabilice e inténtalo de nuevo."
            )
        case .limit:
            return tr(
                "Image limit reached. Stop and save the accepted frames.",
                "Limite de imagem atingido. Pare e salve os quadros aceitos.",
                "Se alcanzó el límite de imagen. Detén la captura y guarda los fotogramas aceptados."
            )
        }
    }
}

struct ScrollingCapture {
    static let maximumFrames = 12
    static let maximumEdge = 1_600
    static let maximumHeight = 12_000
    private static let minimumOverlap = 24
    static let minimumHeight = minimumOverlap * 2
    private var strips: [CGImage] = []
    private var previous: CGImage?
    private var previousRows: [UInt64] = []
    private var height = 0

    var count: Int { strips.count }

    static func accepts(width: Int, height: Int) -> Bool {
        (1...maximumEdge).contains(width) && (minimumHeight...maximumEdge).contains(height)
    }

    mutating func append(_ image: CGImage) throws {
        guard count < Self.maximumFrames else { throw ScrollingCaptureError.limit }
        guard Self.accepts(width: image.width, height: image.height) else { throw ScrollingCaptureError.region }
        guard let rows = Self.signatures(image) else { throw FileActionError.output }
        let strip: CGImage
        if let previous {
            guard image.width == previous.width, image.height == previous.height,
                  let overlap = Self.overlap(between: previousRows, and: rows)
            else { throw ScrollingCaptureError.overlap }
            guard let cropped = image.cropping(to: CGRect(x: 0, y: overlap, width: image.width, height: image.height - overlap))
            else { throw FileActionError.output }
            strip = cropped
        } else {
            strip = image
        }
        guard height + strip.height <= Self.maximumHeight else { throw ScrollingCaptureError.limit }
        previous = image
        previousRows = rows
        strips.append(strip)
        height += strip.height
    }

    func render() throws -> CGImage {
        guard let first = strips.first, let context = Self.bitmap(width: first.width, height: height)
        else { throw FileActionError.output }
        var top = height
        for strip in strips {
            top -= strip.height
            context.draw(strip, in: CGRect(x: 0, y: top, width: strip.width, height: strip.height))
        }
        guard let image = context.makeImage() else { throw FileActionError.output }
        return image
    }

    private static func overlap(between previous: [UInt64], and next: [UInt64]) -> Int? {
        let minimum = max(Self.minimumOverlap, next.count / 4)
        guard previous != next else { return nil }
        var match: Int?
        for length in minimum..<next.count {
            let prefix = next.prefix(length)
            guard previous.suffix(length).elementsEqual(prefix),
                  prefix.contains(where: { $0 != next[0] }) else { continue }
            guard match == nil else { return nil }
            match = length
        }
        return match
    }

    /// A normalização em sRGB e o hash da linha inteira mantêm a comparação em pixels, sem heurísticas de cor.
    static func signatures(_ image: CGImage) -> [UInt64]? {
        guard let context = Self.bitmap(width: image.width, height: image.height), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (0..<image.height).map { row in
            let pixels = data.advanced(by: row * context.bytesPerRow).assumingMemoryBound(to: UInt32.self)
            return UnsafeBufferPointer(start: pixels, count: image.width).reduce(0xcbf29ce484222325) { hash, pixel in
                (hash ^ UInt64(pixel)) &* 0x100000001b3
            }
        }
    }

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        guard let color = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: color,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }
}
