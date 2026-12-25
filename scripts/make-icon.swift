// Renders the app icon: swift scripts/make-icon.swift out.png
import AppKit

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.displayP3)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }
func round(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = round(body, 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: c(0, 0, 0, 0.35))
ctx.addPath(shape); ctx.setFillColor(c(0.07, 0.07, 0.09)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [c(0.17, 0.16, 0.24), c(0.06, 0.06, 0.09)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
let glow = CGGradient(colorsSpace: cs, colors: [c(0.62, 0.48, 1, 0.30), c(0.62, 0.48, 1, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 300), startRadius: 0, endCenter: CGPoint(x: 512, y: 300), endRadius: 420, options: [])
ctx.addPath(shape); ctx.setStrokeColor(c(1, 1, 1, 0.10)); ctx.setLineWidth(4); ctx.strokePath()

// A glass shelf holding three tiles; the middle one is in front.
ctx.addPath(round(CGRect(x: 202, y: 262, width: 620, height: 236), 78)); ctx.setFillColor(c(1, 1, 1, 0.13)); ctx.fillPath()
ctx.addPath(round(CGRect(x: 202, y: 262, width: 620, height: 236), 78)); ctx.setStrokeColor(c(1, 1, 1, 0.28)); ctx.setLineWidth(5); ctx.strokePath()
for (x, y, a) in [(252.0, 326.0, 0.60), (446.0, 356.0, 0.95), (640.0, 326.0, 0.60)] {
    ctx.addPath(round(CGRect(x: x, y: y, width: 132, height: 132), 36)); ctx.setFillColor(c(1, 1, 1, a)); ctx.fillPath()
}
ctx.setShadow(offset: .zero, blur: 30, color: c(0.62, 0.48, 1, 0.9))
ctx.addPath(round(CGRect(x: 472, y: 292, width: 80, height: 22), 11)); ctx.setFillColor(c(0.70, 0.58, 1)); ctx.fillPath()
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
