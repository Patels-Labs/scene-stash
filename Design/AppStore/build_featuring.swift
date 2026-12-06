// App Store featuring art: a header (3840×1646) and a search result (1920×1280), made from raw screenshots.
// usage: swift build_featuring.swift <raw folder> <out folder>
//
// No text: the App Store lays its own title over featuring art and crops the edges, so the phones sit in the middle.
import AppKit

let (inDir, outDir) = (CommandLine.arguments[1], CommandLine.arguments[2])
let amber = CGColor(red: 0.96, green: 0.71, blue: 0.27, alpha: 1)
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func load(_ name: String) -> CGImage {
    NSImage(contentsOfFile: "\(inDir)/\(name).png")!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

/// Phones in a row, the middle one in front and highest, bleeding off the bottom edge.
func render(_ name: String, width W: Int, height H: Int, shots: [String], phoneHeight: Double, gap: Double) {
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(gray: 0, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: W, height: H))
    let centre = CGPoint(x: Double(W) / 2, y: Double(H) * 0.55)
    let glow = CGGradient(colorsSpace: nil, colors: [amber.copy(alpha: 0.45)!, amber.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(glow, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: Double(max(W, H)) * 0.55, options: [])

    let ph = phoneHeight, pw = ph * 1320 / 2868, mid = Double(shots.count - 1) / 2
    // Draw outside in, so the middle phone overlaps its neighbours.
    for i in shots.indices.sorted(by: { abs(Double($0) - mid) > abs(Double($1) - mid) }) {
        let off = Double(i) - mid
        // Top of the middle phone at 12% from the top; each step out sits 6% of a phone lower.
        let top = Double(H) * 0.12 + abs(off) * ph * 0.06
        let f = CGRect(x: Double(W) / 2 - pw / 2 + off * (pw + gap), y: Double(H) - top - ph, width: pw, height: ph)
        let radius = pw * 0.13
        let path = CGPath(roundedRect: f, cornerWidth: radius, cornerHeight: radius, transform: nil)
        c.saveGState()
        c.setShadow(offset: .zero, blur: pw * 0.12, color: CGColor(gray: 0, alpha: 0.9))
        c.addPath(path); c.setFillColor(.black); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(path); c.clip()
        c.draw(load(shots[i]), in: f)
        c.restoreGState()
        c.addPath(path); c.setStrokeColor(CGColor(gray: 1, alpha: 0.16)); c.setLineWidth(pw * 0.004); c.strokePath()
    }
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    print(name)
}

render("header-3840x1646.png", width: 3840, height: 1646, shots: ["library", "episodes", "now", "lineup", "credits"],
       phoneHeight: 1646 * 1.0, gap: 70)
render("search-1920x1280.png", width: 1920, height: 1280, shots: ["lineup", "now", "episodes"],
       phoneHeight: 1280 * 1.0, gap: 50)
