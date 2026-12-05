// 影音盒圖示：黑色圓角方塊＋四色小方塊（對應四個網站）
import AppKit
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func render(_ px: Int, full: Bool = false) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let box = NSRect(x: 100*s, y: 100*s, width: 824*s, height: 824*s)
    // full：給 iPhone 主畫面用，滿版方形（iOS 自己會切圓角），圖案放大置中
    if full { NSGradient(colors: [NSColor(white: 0.18, alpha: 1), NSColor(white: 0.04, alpha: 1)])!.draw(in: NSRect(x: 0, y: 0, width: px, height: px), angle: -90)
        let k: CGFloat = 1.15, o = 512*s*(1-k)   // 以中心放大，四色塊填滿一點
        let t = NSAffineTransform(); t.translateX(by: o, yBy: o); t.scale(by: k); t.concat()
    } else {
    NSGradient(colors: [NSColor(white: 0.18, alpha: 1), NSColor(white: 0.04, alpha: 1)])!.draw(in: NSBezierPath(roundedRect: box, xRadius: 185*s, yRadius: 185*s), angle: -90)
    }
    let cols = [NSColor(red: 0.04, green: 0.33, blue: 0.75, alpha: 1), NSColor(red: 0.86, green: 0.05, blue: 0.08, alpha: 1), NSColor(red: 0.95, green: 0.10, blue: 0.10, alpha: 1), NSColor(red: 0.10, green: 0.62, blue: 0.36, alpha: 1)]
    for (i, c) in cols.enumerated() {
        let x = 230 + CGFloat(i % 2) * 300, y = 520 - CGFloat(i / 2) * 230
        c.setFill(); NSBezierPath(roundedRect: NSRect(x: x*s, y: y*s, width: 264*s, height: 190*s), xRadius: 36*s, yRadius: 36*s).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
if CommandLine.arguments.count > 2 { try! render(Int(CommandLine.arguments[2])!, full: true).write(to: URL(fileURLWithPath: "\(out)/touch.png")); exit(0) }
for (n, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    try! render(px).write(to: URL(fileURLWithPath: "\(out)/icon_\(n).png"))
}
