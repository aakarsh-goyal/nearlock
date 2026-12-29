// Places the captured menu panel on the README backdrop, with rounded corners and a shadow.
import AppKit
let panel = NSImage(contentsOfFile: CommandLine.arguments[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let pad = 80, w = panel.width + pad * 2, h = panel.height + pad * 2
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let colors = [(0.07, 0.11, 0.27), (0.16, 0.36, 0.62), (0.22, 0.66, 0.66)].map { CGColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: 1) }
c.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
let rect = CGRect(x: pad, y: pad, width: panel.width, height: panel.height)
let shape = CGPath(roundedRect: rect, cornerWidth: 34, cornerHeight: 34, transform: nil)
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -16), blur: 48, color: CGColor(gray: 0, alpha: 0.4))
c.addPath(shape); c.setFillColor(CGColor(gray: 0.95, alpha: 1)); c.fillPath()
c.restoreGState()
c.addPath(shape); c.clip(); c.draw(panel, in: rect)
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
