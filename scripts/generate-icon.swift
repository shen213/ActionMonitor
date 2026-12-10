// Run from the project root: swift scripts/generate-icon.swift
import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

func render(_ pixels: Int, at url: URL) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    let tile = CGPath(roundedRect: CGRect(x: 99, y: 104, width: 826, height: 826),
                      cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 24,
                      color: CGColor(gray: 0, alpha: 0.24))
    context.addPath(tile)
    context.fillPath()
    context.restoreGState()
    context.addPath(tile)
    context.clip()
    let gradient = CGGradient(colorsSpace: space,
                              colors: [rgb(0.18, 0.33, 0.41), rgb(0.055, 0.12, 0.19)] as CFArray,
                              locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 240, y: 920), end: CGPoint(x: 760, y: 110), options: [])
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(pixels <= 32 ? 64 : 52)
    context.setStrokeColor(rgb(0.63, 0.96, 0.90))
    let points = [CGPoint(x: 224, y: 488), CGPoint(x: 359, y: 488), CGPoint(x: 454, y: 674),
                  CGPoint(x: 564, y: 350), CGPoint(x: 656, y: 524), CGPoint(x: 800, y: 524)]
    context.addLines(between: points)
    context.strokePath()
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

let fm = FileManager.default
let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: temp) }
let iconset = temp.appendingPathComponent("AppIcon.iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: false)
for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let suffix = scale == 1 ? "" : "@2x"
        try render(size * scale, at: iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", "-o", "Resources/AppIcon.icns", iconset.path]
try task.run()
task.waitUntilExit()
if task.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
