// Reads a PNG. Prints JSON: OCR text lines with boxes (pixels, top-left origin) and, per pixel column,
// the vertical runs of pixels matching each chart category colour (within 8 per channel).
import Foundation
import Vision
import AppKit
let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let img = NSImage(contentsOf: url), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { exit(2) }
let W = cg.width, H = cg.height
// Whole image first, then overlapping horizontal bands: Vision misses small isolated text (axis
// labels) on a tall image. A band's line is added only where no line was found yet.
func recognize(_ img: CGImage) -> [(String, Double, Double, Double, Double)] {
  let req = VNRecognizeTextRequest()
  req.recognitionLevel = .accurate
  req.usesLanguageCorrection = false
  try? VNImageRequestHandler(cgImage: img).perform([req])
  let w = Double(img.width), h = Double(img.height)
  return (req.results ?? []).compactMap { o in
    guard let t = o.topCandidates(1).first else { return nil }
    let b = o.boundingBox
    return (t.string, Double(b.minX) * w, (1 - Double(b.maxY)) * h, Double(b.width) * w, Double(b.height) * h)
  }
}
var lines: [[String: Any]] = []
for (t, x, y, w, h) in recognize(cg) { lines.append(["t": t, "x": x, "y": y, "w": w, "h": h]) }
var top = 0
while top < H {
  let bh = min(300, H - top)
  if let band = cg.cropping(to: CGRect(x: 0, y: top, width: W, height: bh)) {
    for (t, x, y, w, h) in recognize(band) {
      let cx = x + w / 2, cy = Double(top) + y + h / 2
      let seen = lines.contains { l in
        let lx = l["x"] as! Double, ly = l["y"] as! Double, lw = l["w"] as! Double, lh = l["h"] as! Double
        return lh < 2 * h && cx >= lx - 2 && cx <= lx + lw + 2 && cy >= ly - 2 && cy <= ly + lh + 2
      }
      if !seen { lines.append(["t": t, "x": x, "y": Double(top) + y, "w": w, "h": h]) }
    }
  }
  if top + bh >= H { break }
  top += 200
}
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
var buf = [UInt8](repeating: 0, count: W * H * 4)
let ctx = CGContext(data: &buf, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
let colours: [(Int, Int, Int)] = [(0xE4, 0x57, 0x2E), (0x4C, 0x78, 0xA8), (0xF2, 0xB7, 0x01), (0x8E, 0x6C, 0x8A), (0x54, 0xA2, 0x4B)]
// per column: vertical runs of one category colour, [top y, bottom y, category index]
var runs = [[[Int]]](repeating: [], count: W)
for x in 0..<W {
  var cur = -1, start = 0
  for y in 0...H {
    var k = -1
    if y < H {
      let i = (y * W + x) * 4; let r = Int(buf[i]), g = Int(buf[i + 1]), b = Int(buf[i + 2])
      if let j = colours.firstIndex(where: { abs(r - $0.0) <= 8 && abs(g - $0.1) <= 8 && abs(b - $0.2) <= 8 }) { k = j }
    }
    if k != cur { if cur >= 0 { runs[x].append([start, y - 1, cur]) }; cur = k; start = y }
  }
}
let out: [String: Any] = ["w": W, "h": H, "lines": lines, "runs": runs]
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: out))
