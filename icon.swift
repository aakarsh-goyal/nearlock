import AppKit
let out = CommandLine.arguments[1]
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let s = CGFloat(px), body = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
        let shape = NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18)
        NSGradient(starting: NSColor(red: 0.16, green: 0.78, blue: 0.75, alpha: 1), ending: NSColor(red: 0.22, green: 0.24, blue: 0.70, alpha: 1))!.draw(in: shape, angle: -70)
        for (r, a) in [(0.33, 0.12), (0.25, 0.18)] {
            NSColor.white.withAlphaComponent(a).setFill()
            NSBezierPath(ovalIn: NSRect(x: s * (0.5 - r), y: s * (0.5 - r), width: s * 2 * r, height: s * 2 * r)).fill()
        }
        let config = NSImage.SymbolConfiguration(pointSize: s * 0.32, weight: .semibold).applying(.init(paletteColors: [.white]))
        let lock = NSImage(systemSymbolName: "lock.open.fill", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
        lock.draw(in: NSRect(x: (s - lock.size.width) / 2, y: (s - lock.size.height) / 2, width: lock.size.width, height: lock.size.height))
        let name = scale == 1 ? "icon_\(size)x\(size).png" : "icon_\(size)x\(size)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
    }
}
