import AppKit
import Testing
@testable import NotchLimits

@MainActor
@Suite("Notch motion")
struct NotchMotionTests {
    @Test func theGlassShadeFadesAsTheNotchOpens() {
        let compact = NotchBackdrop.glassShadeOpacity(progress: 0)
        let halfway = NotchBackdrop.glassShadeOpacity(progress: 0.5)
        #expect(compact >= 0.75 && compact < 1)
        #expect(halfway > 0 && halfway < compact)
        #expect(NotchBackdrop.glassShadeOpacity(progress: 1) == 0)
    }

    @Test func resizingTheViewportKeepsTheCanvasFixedOnScreen() {
        let canvas = NSView()
        let viewport = NotchViewport(canvas: canvas, canvasSize: CGSize(width: 460, height: 720))
        let anchor = CGPoint(x: 720, y: 932)
        for size in [CGSize(width: 297, height: 32), CGSize(width: 460, height: 720), CGSize(width: 112, height: 32)] {
            let origin = CGPoint(x: anchor.x - size.width / 2, y: anchor.y - size.height)
            viewport.frame = CGRect(origin: origin, size: size)
            #expect(canvas.frame.size == viewport.canvasSize)
            #expect(canvas.frame.midX + origin.x == anchor.x)
            #expect(canvas.frame.maxY + origin.y == anchor.y)
        }
    }

    @Test func theRevealGrowsFromTheSameAnchorWithoutOvershooting() {
        let bounds = CGRect(x: 0, y: 0, width: 460, height: 395)
        let start = CGSize(width: 297, height: 32)
        var shape = NotchSilhouette(compact: start, expandedWidth: 380, floating: false, progress: 0)
        var previous = start
        for step in 0...20 {
            shape.progress = CGFloat(step) / 20
            let frame = shape.outline(in: bounds)
            #expect(frame.midX == bounds.midX && frame.minY == bounds.minY)
            #expect(frame.width >= previous.width && frame.height >= previous.height)
            #expect(frame.width <= 380 && frame.height <= bounds.height)
            previous = frame.size
        }
        #expect(previous == CGSize(width: 380, height: 395))
    }

    @Test func theCompactAndExpandedLabelsNeverCrossOverEachOther() {
        for step in 0...20 {
            let progress = CGFloat(step) / 20
            let compact = NotchMotionContent(progress: progress, expanded: false).opacity
            let expanded = NotchMotionContent(progress: progress, expanded: true).opacity
            #expect(compact * expanded == 0)
        }
    }
}
