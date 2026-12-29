import AppKit

let dir = URL(fileURLWithPath: ".build/Widget.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let px = size * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
        let s = CGFloat(px) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: s, y: s)
        let card = NSBezierPath(
            roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 200, yRadius: 200)
        NSGradient(
            starting: NSColor(srgbRed: 0.17, green: 0.2, blue: 0.3, alpha: 1),
            ending: NSColor(srgbRed: 0.03, green: 0.05, blue: 0.11, alpha: 1))!.draw(in: card, angle: -90)
        NSColor.white.withAlphaComponent(0.28).setStroke()
        card.lineWidth = 5
        card.stroke()
        for (i, height) in [180, 350, 540, 300, 140].enumerated() {
            let rect = NSRect(x: 216 + i * 128, y: 512 - height / 2, width: 80, height: height)
            let rail = NSBezierPath(roundedRect: rect, xRadius: 40, yRadius: 40)
            NSColor(srgbRed: 0.35, green: 0.92 - Double(i) * 0.04, blue: 0.72 + Double(i) * 0.07, alpha: 1)
                .setFill()
            rail.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(file))
    }
}
