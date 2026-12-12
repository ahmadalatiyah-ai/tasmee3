// Draws the app icon: the same mark as Logo in Look.swift. Run: swift main.swift out.png
import AppKit
let n = 1024.0, cs = CGColorSpace(name: CGColorSpace.sRGB)!
let g = CGContext(data: nil, width: Int(n), height: Int(n), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func c(_ h: Int, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: a) }
func star(_ r: Double) -> CGPath {
    let p = CGMutablePath(), inner = r * cos(.pi / 4) / cos(.pi / 8)
    for i in 0..<16 {
        let a = Double(i) * .pi / 8, d = i % 2 == 0 ? r : inner, q = CGPoint(x: n / 2 + d * cos(a), y: n / 2 + d * sin(a))
        if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
    }
    p.closeSubpath(); return p
}
g.drawRadialGradient(CGGradient(colorsSpace: cs, colors: [c(0x1F5A4B), c(0x0E2621)] as CFArray, locations: [0, 1])!,
                     startCenter: CGPoint(x: n / 2, y: n * 0.62), startRadius: 0, endCenter: CGPoint(x: n / 2, y: n / 2), endRadius: n * 0.75, options: .drawsAfterEndLocation)
g.setLineJoin(.round)
g.addPath(star(n * 0.47)); g.setStrokeColor(c(0xFFFFFF, 0.05)); g.setLineWidth(6); g.strokePath()
g.addPath(star(n * 0.36)); g.setFillColor(c(0x0E2621, 0.55)); g.fillPath()
g.addPath(star(n * 0.36)); g.setStrokeColor(c(0xE9C46A)); g.setLineWidth(34); g.strokePath()
g.setFillColor(c(0x8FE3CA))
for (i, h) in [0.16, 0.30, 0.44, 0.30, 0.16].enumerated() {
    let s = n * 0.80, w = s * 0.062, x = n / 2 + (Double(i) - 2) * s * 0.107 - w / 2
    g.addPath(CGPath(roundedRect: CGRect(x: x, y: n / 2 - s * h / 2, width: w, height: s * h), cornerWidth: w / 2, cornerHeight: w / 2, transform: nil))
}
g.fillPath()
try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
