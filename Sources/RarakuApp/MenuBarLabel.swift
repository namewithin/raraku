import AppKit
import SwiftUI

/// The menu-bar glyph: a frontal stone head, 18 x 18 points, drawn from the path below. A template image,
/// so the menu bar tints it to match the bar.
let menuBarGlyph: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
        let tokens = glyphPath.split(separator: " ").map(String.init)
        let p = NSBezierPath()
        var i = 0
        func number() -> Double {
            guard let v = Double(tokens[i]) else { fatalError("Unexpected path token: \(tokens[i])") }
            i += 1; return v
        }
        func point() -> NSPoint { let x = number(); return NSPoint(x: x, y: number()) }
        while i < tokens.count {
            let command = tokens[i]; i += 1
            switch command {
            case "M": p.move(to: point())
            case "L": p.line(to: point())
            case "Z": p.close()
            default: fatalError("Unexpected path command: \(command)")
            }
        }
        p.windingRule = .evenOdd
        NSColor.black.setFill()
        p.fill()
        return true
    }
    image.isTemplate = true
    return image
}()

private let glyphPath = "M 5 1.5 L 13 1.5 L 14.5 11 L 12 14 L 12 16.5 L 6 16.5 L 6 14 L 3.5 11 Z M 5.5 5.5 L 8 5.5 L 7.5 7 L 5.5 7 Z M 10 5.5 L 12.5 5.5 L 12.5 7 L 10.5 7 Z M 8.5 7 L 9.5 7 L 10.4 10 L 7.6 10 Z M 6.8 11.5 L 11.2 11.5 L 11.2 12.7 L 6.8 12.7 Z"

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
