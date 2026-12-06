// Frames raw iPhone screenshots (1320×2868) with a caption for the App Store.
// usage: swift build_screenshots.swift <raw folder> <out folder>
//
// Captions follow the app: an amber eyebrow over a bold white line in sentence case, like the eyebrows and
// headings on Now. The glow behind each caption takes its colour from the screenshot's art, the way the
// Live Activity takes its tint from the poster.
import AppKit
import CoreImage

struct Shot {
    let file: String
    let eyebrow: String
    let headline: String
    /// Regions to blur out, in screenshot pixels from the top left: other apps' icons, badges, the carrier name.
    var hide: [CGRect] = []
}

let shots: [Shot] = [
    Shot(file: "now.png", eyebrow: "Now", headline: "Pick up right where\nyou left off"),
    Shot(file: "lineup.png", eyebrow: "Line-ups", headline: "Plan the night.\nKnow when it ends."),
    Shot(file: "lockscreen.png", eyebrow: "Now Showing", headline: "Time left, on your\nLock Screen",
         hide: [CGRect(x: 120, y: 55, width: 300, height: 90)]),
    Shot(file: "credits.png", eyebrow: "After the Credits", headline: "Know if there's a scene\nafter the credits"),
    Shot(file: "episodes.png", eyebrow: "Every Episode", headline: "Always know\nwhat's next"),
    Shot(file: "nights.png", eyebrow: "Movie Nights", headline: "Plan a night out\nat the cinema"),
    Shot(file: "library.png", eyebrow: "Your Library", headline: "Everything you've\nwatched, rated"),
    Shot(file: "widgets.png", eyebrow: "Widgets", headline: "What's on, right on\nyour Home Screen",
         hide: [CGRect(x: 0, y: 2420, width: 1320, height: 448)]),
]

let (inDir, outDir) = (CommandLine.arguments[1], CommandLine.arguments[2])
let W = 1320, H = 2868
let amber = CGColor(red: 0.96, green: 0.71, blue: 0.27, alpha: 1)
let ci = CIContext()
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func text(_ s: String, font: NSFont, color: CGColor, lineHeight: CGFloat) -> NSAttributedString {
    let p = NSMutableParagraphStyle()
    p.alignment = .center
    p.minimumLineHeight = lineHeight
    p.maximumLineHeight = lineHeight
    return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(cgColor: color)!, .paragraphStyle: p])
}

/// Blurs the given regions hard enough that icons and text become soft colour.
func hiding(_ rects: [CGRect], in image: CGImage) -> CGImage {
    guard !rects.isEmpty else { return image }
    var out = CIImage(cgImage: image)
    for r in rects {
        let flipped = CGRect(x: r.minX, y: CGFloat(H) - r.maxY, width: r.width, height: r.height) // Core Image is bottom-up
        let blurred = out.clampedToExtent().applyingGaussianBlur(sigma: 60).cropped(to: flipped)
        out = blurred.composited(over: out)
    }
    return ci.createCGImage(out, from: CGRect(x: 0, y: 0, width: W, height: H))!
}

/// The average colour of the top of the screenshot, where the art is; amber if that's near black.
func glowColour(_ image: CGImage) -> CGColor {
    let top = CGRect(x: 0, y: CGFloat(H) * 0.6, width: CGFloat(W), height: CGFloat(H) * 0.4)
    let avg = CIImage(cgImage: image).applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: top)])
    var px = [UInt8](repeating: 0, count: 4)
    ci.render(avg, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    let (r, g, b) = (CGFloat(px[0]) / 255, CGFloat(px[1]) / 255, CGFloat(px[2]) / 255)
    guard max(r, g, b) > 0.2 else { return amber }
    // Lift it to full brightness so the glow reads as colour, not grey.
    let k = 1 / max(r, g, b)
    return CGColor(red: r * k, green: g * k, blue: b * k, alpha: 1)
}

for (i, shot) in shots.enumerated() {
    guard let loaded = NSImage(contentsOfFile: "\(inDir)/\(shot.file)")?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        print("missing \(shot.file)"); continue
    }
    let raw = hiding(shot.hide, in: loaded)
    // Opaque RGB: App Store Connect rejects screenshots with an alpha channel.
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(gray: 0, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: W, height: H))
    let tint = glowColour(raw)
    let glow = CGGradient(colorsSpace: nil, colors: [tint.copy(alpha: 0.42)!, tint.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(glow, startCenter: CGPoint(x: W / 2, y: H - 260), startRadius: 0,
                         endCenter: CGPoint(x: W / 2, y: H - 260), endRadius: 1200, options: [])

    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let eyebrow = text(shot.eyebrow, font: .systemFont(ofSize: 50, weight: .semibold), color: amber, lineHeight: 60)
    let headline = text(shot.headline, font: .systemFont(ofSize: 104, weight: .bold), color: .white, lineHeight: 118)
    eyebrow.draw(in: CGRect(x: 60, y: H - 210, width: W - 120, height: 70))
    headline.draw(in: CGRect(x: 40, y: H - 490, width: W - 80, height: 260))
    NSGraphicsContext.current = nil

    // The screenshot, scaled down with the phone's rounded corners and a hairline edge.
    let scale = 0.78, w = Double(W) * scale, h = Double(H) * scale
    let frame = CGRect(x: (Double(W) - w) / 2, y: 70, width: w, height: h)
    let path = CGPath(roundedRect: frame, cornerWidth: 110, cornerHeight: 110, transform: nil)
    c.saveGState()
    c.setShadow(offset: .zero, blur: 90, color: CGColor(gray: 0, alpha: 0.95))
    c.addPath(path); c.setFillColor(.black); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(path); c.clip()
    c.draw(raw, in: frame)
    c.restoreGState()
    c.addPath(path); c.setStrokeColor(CGColor(gray: 1, alpha: 0.16)); c.setLineWidth(3); c.strokePath()

    let name = String(format: "%02d-%@.png", i + 1, shot.eyebrow.lowercased().replacingOccurrences(of: " ", with: "-"))
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    print(name)
}
