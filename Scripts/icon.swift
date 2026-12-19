// 元の絵（Scripts/icon.png）を macOS の角丸に切り抜き、各サイズを書き出す。使い方：swift Scripts/icon.swift <出力の .iconset>
import AppKit

let out = URL(filePath: CommandLine.arguments[1])
let art = NSImage(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "icon.png"))!
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let box = NSRect(x: 100, y: 100, width: 824, height: 824)
    NSBezierPath(roundedRect: box, xRadius: 185, yRadius: 185).addClip()
    art.draw(in: box)
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appending(path: "icon_\(size)x\(size)@2x.png"))
}
