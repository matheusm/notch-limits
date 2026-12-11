import AppKit
import CoreImage.CIFilterBuiltins
import CoreText
import ImageIO
import PDFKit
import Testing
@testable import NotchLimits

@Suite struct FileActionsMediaTests {
    @Test func videoGIFSamplesAndEncodesAtMostTenSeconds() async throws {
        let frame = solid(red: 1, green: 0)
        var requested: [Double] = []
        let video = try await FileActions.videoGIF(duration: 40) { seconds in
            requested.append(seconds)
            return frame
        }
        let reader = try #require(CGImageSourceCreateWithData(video as CFData, nil))
        #expect(requested == (0..<80).map { Double($0) / 8 })
        #expect(CGImageSourceGetCount(reader) == 80)
        #expect(CGImageSourceCreateImageAtIndex(reader, 0, nil)?.width == 96)
    }

    @Test func imageConversionAndGIFPreserveFrameOrderAndSize() throws {
        let folder = TempDir()
        let red = try writeImage(in: folder, named: "red.png", image: solid(red: 1, green: 0))
        let green = try writeImage(in: folder, named: "green.png", image: solid(red: 0, green: 1))
        let jpeg = try FileActions.imageData([red], type: .jpeg)
        let jpegSource = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        #expect(CGImageSourceGetType(jpegSource) as String? == "public.jpeg")
        #expect(CGImageSourceCreateImageAtIndex(jpegSource, 0, nil)?.width == 96)
        let gif = try FileActions.imageData([green, red], type: .gif)
        let gifSource = try #require(CGImageSourceCreateWithData(gif as CFData, nil))
        #expect(CGImageSourceGetCount(gifSource) == 2)
        for index in 0..<2 {
            let image = try #require(CGImageSourceCreateImageAtIndex(gifSource, index, nil))
            let expected = index == 0 ? 1 : 0
            let sample = bitmap(width: 1, height: 1)
            sample.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let pixels = try #require(sample.data).assumingMemoryBound(to: UInt8.self)
            #expect(pixels[expected] > pixels[1 - expected])
        }
    }

    @Test func compressKeepsOriginalAndCreatesASmallerJPEG() throws {
        let folder = TempDir()
        let original = try writeImage(in: folder, named: "poster.png", image: solid(red: 1, green: 0, width: 2048, height: 2048))
        var originalBytes = try Data(contentsOf: original)
        originalBytes.append(Data(repeating: 0, count: 250_000))
        try originalBytes.write(to: original)
        let output = URL(fileURLWithPath: folder.path).appendingPathComponent("compressed.jpg")
        try FileAction.compress.export([original], to: output)
        let compressed = try Data(contentsOf: output)
        #expect(try Data(contentsOf: original) == originalBytes)
        #expect(compressed.count < originalBytes.count)
        #expect(try FileActions.image(at: output).width == 1920)
    }

    @Test func detectsQRWithoutOpeningThePayload() throws {
        let filter = CIFilter.qrCodeGenerator()
        let payload = "https://example.test/sample"
        filter.message = Data(payload.utf8)
        let image = try #require(filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)))
        let rendered = try #require(CIContext().createCGImage(image, from: image.extent))
        let folder = TempDir()
        let url = try writeImage(in: folder, named: "code.png", image: rendered)
        #expect(try FileActions.recognize(url, qr: true) == payload)
    }

    @Test func readsTextFromAnImageFixture() throws {
        let phrase = "LOCAL FILE ACTIONS"
        let context = bitmap(width: 680, height: 126)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 680, height: 126))
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica-Bold" as CFString, 48, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        context.textPosition = CGPoint(x: 14, y: 44)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: phrase, attributes: attributes)), context)
        let folder = TempDir()
        let url = try writeImage(in: folder, named: "text.png", image: try #require(context.makeImage()))
        #expect(try FileActions.recognize(url, qr: false) == phrase)
    }

    @Test @MainActor func mergesPDFsInSelectionOrder() throws {
        let folder = TempDir()
        let wide = try writePDF(in: folder, name: "wide.pdf", width: 160, height: 100)
        let tall = try writePDF(in: folder, name: "tall.pdf", width: 100, height: 160)
        let data = try FileActions.mergePDFs([tall, wide])
        let merged = try #require(PDFDocument(data: data))
        #expect(merged.pageCount == 2)
        #expect(merged.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 100, height: 160))
        #expect(merged.page(at: 1)?.bounds(for: .mediaBox).size == CGSize(width: 160, height: 100))
        #expect(PDFDocument(url: tall)?.pageCount == 1)
    }

    @MainActor private func writePDF(in folder: TempDir, name: String, width: Int, height: Int) throws -> URL {
        let image = solid(red: 1, green: 0, width: width, height: height)
        let size = NSSize(width: width, height: height)
        let page = try #require(PDFPage(image: NSImage(cgImage: image, size: size)))
        let document = PDFDocument()
        document.insert(page, at: 0)
        let url = URL(fileURLWithPath: folder.path).appendingPathComponent(name)
        try #require(document.write(to: url))
        return url
    }

    private func writeImage(in folder: TempDir, named name: String, image: CGImage) throws -> URL {
        let url = URL(fileURLWithPath: folder.path).appendingPathComponent(name)
        let writer = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(writer, image, nil)
        try #require(CGImageDestinationFinalize(writer))
        return url
    }

    private func solid(red: CGFloat, green: CGFloat, width: Int = 96, height: Int = 80) -> CGImage {
        let context = bitmap(width: width, height: height)
        context.setFillColor(red: red, green: green, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func bitmap(width: Int, height: Int) -> CGContext {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
    }
}
