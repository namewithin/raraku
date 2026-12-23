import AppKit
import SwiftUI

/// The menu-bar glyph: a frontal stone head, 18 x 18 points, drawn from the shapes below. A template image,
/// so the menu bar tints it to match the bar.
let menuBarGlyph: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
        let path = NSBezierPath()
        for shape in glyphShapes {
            for (n, point) in shape.enumerated() {
                let p = NSPoint(x: point.0, y: point.1)
                if n == 0 { path.move(to: p) } else { path.line(to: p) }
            }
            path.close()
        }
        path.windingRule = .evenOdd
        NSColor.black.setFill()
        path.fill()
        return true
    }
    image.isTemplate = true
    return image
}()

/// Closed outlines in points, y down: the head, two eyes, the nose, the mouth. Even-odd, so the last four are holes.
private let glyphShapes: [[(Double, Double)]] = [
    [(5, 1.5), (13, 1.5), (14.5, 11), (12, 14), (12, 16.5), (6, 16.5), (6, 14), (3.5, 11)],
    [(5.5, 5.5), (8, 5.5), (7.5, 7), (5.5, 7)],
    [(10, 5.5), (12.5, 5.5), (12.5, 7), (10.5, 7)],
    [(8.5, 7), (9.5, 7), (10.4, 10), (7.6, 10)],
    [(6.8, 11.5), (11.2, 11.5), (11.2, 12.7), (6.8, 12.7)],
]

/// The glyph as a view; the label and the glyph PNG both draw it.
struct MenuBarGlyph: View {
    var body: some View { Image(nsImage: menuBarGlyph).renderingMode(.template) }
}

/// What the menu bar shows: the glyph, then the title text.
struct MenuBarLabel: View {
    var title: String

    var body: some View {
        HStack(spacing: 4) {
            MenuBarGlyph()
            Text(title)
        }
    }
}
