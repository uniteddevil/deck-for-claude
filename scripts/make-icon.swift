import AppKit

// Usage: swift make-icon.swift <out.iconset dir>
// A dark rounded tile with four overlapping coloured "profile" squares.
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let tile = NSRect(x: s * 0.06, y: s * 0.06, width: s * 0.88, height: s * 0.88)
    let bg = NSBezierPath(roundedRect: tile, xRadius: s * 0.2, yRadius: s * 0.2)
    NSGradient(colors: [NSColor(white: 0.20, alpha: 1), NSColor(white: 0.08, alpha: 1)])!.draw(in: bg, angle: -90)

    let colors: [NSColor] = [
        NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1),
        NSColor(red: 0.29, green: 0.53, blue: 0.85, alpha: 1),
        NSColor(red: 0.36, green: 0.67, blue: 0.42, alpha: 1),
        NSColor(red: 0.56, green: 0.42, blue: 0.82, alpha: 1),
    ]
    let card = s * 0.30
    let origins = [(0.22, 0.48), (0.48, 0.48), (0.22, 0.22), (0.48, 0.22)]
    for (i, o) in origins.enumerated() {
        let r = NSRect(x: s * o.0, y: s * o.1, width: card, height: card)
        colors[i].setFill()
        NSBezierPath(roundedRect: r, xRadius: card * 0.28, yRadius: card * 0.28).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    try! render(px).write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}
