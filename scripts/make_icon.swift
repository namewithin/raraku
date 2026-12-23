// Draws the app icon (a frontal stone head over an hourglass, on a green tile) and writes Resources/AppIcon.icns.
// Run from the repo root: swift scripts/make_icon.swift
// Needs only the macOS command line tools (CoreGraphics, ImageIO, iconutil).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// A path from "M x y L x y Q cx cy x y C ... Z" text, in 1024-point top-left coordinates.
func path(_ data: String) -> CGPath {
    let tokens = data.split(separator: " ").map(String.init)
    let p = CGMutablePath()
    var i = 0
    func n() -> CGFloat { defer { i += 1 }; return CGFloat(Double(tokens[i])!) }
    func point() -> CGPoint { CGPoint(x: n(), y: n()) }
    while i < tokens.count {
        let command = tokens[i]; i += 1
        switch command {
        case "M": p.move(to: point())
        case "L": p.addLine(to: point())
        case "Q": let c = point(); p.addQuadCurve(to: point(), control: c)
        case "C": let a = point(), b = point(); p.addCurve(to: point(), control1: a, control2: b)
        case "Z": p.closeSubpath()
        default: fatalError("Unexpected path command: \(command)")
        }
    }
    return p
}

func draw(_ s: Int) -> CGImage? {
    guard let c = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.translateBy(x: 0, y: CGFloat(s)); c.scaleBy(x: CGFloat(s) / 1024, y: -CGFloat(s) / 1024)   // top-left origin
    func fill(_ data: String, _ hex: UInt32) {
        c.setFillColor(color(hex)); c.addPath(path(data)); c.fillPath(using: .evenOdd)
    }
    let tile = path("M 284 64 L 740 64 C 895 64 960 129 960 284 L 960 740 C 960 895 895 960 740 960 L 284 960 C 129 960 64 895 64 740 L 64 284 C 64 129 129 64 284 64 Z")
    c.saveGState()
    let k = CGFloat(s) / 1024   // the shadow is in device pixels: scale it with the size
    c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 22 * k, color: color(0x000000, 0.30))
    c.setFillColor(color(0x233B35)); c.addPath(tile); c.fillPath()
    c.restoreGState()
    c.saveGState(); c.addPath(tile); c.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                              colors: [color(0x49574D), color(0x233B35)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(gradient, start: CGPoint(x: 180, y: 64), end: CGPoint(x: 820, y: 960), options: [])
    c.setStrokeColor(color(0xFFFFFF, 0.10)); c.setLineWidth(5); c.addPath(tile); c.strokePath()
    // the head
    fill("M 352 206 Q 512 177 672 206 L 708 542 Q 712 613 652 656 L 630 682 L 394 682 L 372 656 Q 312 613 316 542 Z", 0xDED6B9)
    fill("M 352 206 L 423 194 L 398 522 Q 392 597 433 661 L 394 682 L 372 656 Q 312 613 316 542 Z", 0x9FA78F)
    fill("M 333 353 L 477 332 L 512 349 L 547 332 L 691 353 L 699 405 L 547 391 L 477 391 L 325 405 Z", 0x8C937D)
    fill("M 363 414 L 462 414 L 450 463 L 363 463 Z M 661 414 L 562 414 L 574 463 L 661 463 Z", 0x42564C)
    fill("M 486 397 L 538 397 L 566 541 L 512 563 L 458 541 Z", 0xB1B49B)
    fill("M 415 583 L 609 583 L 594 617 L 430 617 Z", 0x6B7865)
    // its base is an hourglass with warm sand
    fill("M 390 662 L 634 662 L 634 700 L 598 700 Q 587 747 548 767 Q 589 789 598 828 L 634 828 L 634 863 L 390 863 L 390 828 L 426 828 Q 435 789 476 767 Q 437 747 426 700 L 390 700 Z", 0xE2D6B8)
    fill("M 460 711 L 564 711 Q 550 738 512 756 Q 474 738 460 711 Z M 456 826 Q 474 788 512 778 Q 550 788 568 826 Z", 0xD18862)
    c.restoreGState()
    return c.makeImage()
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
