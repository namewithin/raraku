// Draws the app icon (a stylised stone head on a dark tile) and writes Resources/AppIcon.icns.
// Run from the repo root: swift scripts/make_icon.swift
// Needs only the macOS command line tools (CoreGraphics, ImageIO, iconutil).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func draw(_ s: Int) -> CGImage? {
    let size = CGFloat(s)
    guard let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.scaleBy(x: size / 1024, y: size / 1024)
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1) }

    // tile
    let tile = CGPath(roundedRect: CGRect(x: 64, y: 64, width: 896, height: 896), cornerWidth: 200, cornerHeight: 200, transform: nil)
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                         colors: [rgb(38, 58, 82), rgb(18, 26, 40)] as CFArray, locations: [0, 1])
    if let sky { ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 960), end: CGPoint(x: 0, y: 64), options: []) }
    ctx.restoreGState()

    // head: a tall block, slightly narrower at the chin
    let head = CGMutablePath()
    head.move(to: CGPoint(x: 330, y: 170))
    head.addLine(to: CGPoint(x: 694, y: 170))
    head.addLine(to: CGPoint(x: 740, y: 760))
    head.addQuadCurve(to: CGPoint(x: 284, y: 760), control: CGPoint(x: 512, y: 850))
    head.closeSubpath()
    ctx.saveGState()
    ctx.addPath(head); ctx.clip()
    let stone = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                           colors: [rgb(214, 206, 192), rgb(150, 144, 134)] as CFArray, locations: [0, 1])
    if let stone { ctx.drawLinearGradient(stone, start: CGPoint(x: 284, y: 0), end: CGPoint(x: 740, y: 0), options: []) }
    ctx.restoreGState()

    // brow, nose, mouth, eye hollows
    ctx.setFillColor(rgb(96, 92, 86))
    ctx.fill(CGRect(x: 300, y: 560, width: 424, height: 44))                       // brow ridge
    ctx.fill(CGRect(x: 350, y: 470, width: 100, height: 90))                       // left eye
    ctx.fill(CGRect(x: 574, y: 470, width: 100, height: 90))                       // right eye
    let nose = CGMutablePath()
    nose.move(to: CGPoint(x: 512, y: 560)); nose.addLine(to: CGPoint(x: 566, y: 330))
    nose.addLine(to: CGPoint(x: 458, y: 330)); nose.closeSubpath()
    ctx.addPath(nose); ctx.fillPath()
    ctx.fill(CGRect(x: 390, y: 240, width: 244, height: 36))                       // mouth

    // a cache-miss mark: a coral dot on the tile corner
    ctx.setFillColor(rgb(228, 87, 46))
    ctx.fillEllipse(in: CGRect(x: 740, y: 700, width: 150, height: 150))
    return ctx.makeImage()
}

func write(_ image: CGImage, to path: String) {
    guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let set = NSTemporaryDirectory() + "raraku-icon-\(getpid()).iconset"
try FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        guard let img = draw(base * scale) else { continue }
        write(img, to: set + "/icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png")
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set, "-o", out]
try p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(atPath: set)
exit(p.terminationStatus)
