// Gera o ícone da app: swift scripts/icon.swift saida.iconset
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform()
    t.scale(by: CGFloat(px) / 1024)
    t.concat()
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    NSGradient(starting: rgb(0.10, 0.30, 0.62), ending: rgb(0.16, 0.55, 0.90))!.draw(in: box(100, 100, 824, 824, 185), angle: 90)
    rgb(0.88, 0.62, 0.12).setFill()
    box(232, 560, 270, 170, 36).fill()
    box(232, 300, 560, 370, 40).fill()
    NSGradient(starting: rgb(0.98, 0.74, 0.22), ending: rgb(1.0, 0.86, 0.45))!.draw(in: box(232, 290, 560, 320, 40), angle: 90)
    rgb(0.13, 0.42, 0.78).setFill()
    box(392, 290, 240, 90, 28).fill()
    return rep.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] {
    try draw(s).write(to: out.appendingPathComponent("icon_\(s)x\(s).png"))
    try draw(s * 2).write(to: out.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
