// swift tools/make-icon.swift Resources/AppIcon.icns
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

private func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    let red = CGFloat((hex >> 16) & 255) / 255
    let green = CGFloat((hex >> 8) & 255) / 255
    let blue = CGFloat(hex & 255) / 255
    return CGColor(colorSpace: rgb, components: [red, green, blue, alpha])!
}

func render(size: Int) -> CGImage {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: 1024)
    context.scaleBy(x: 1, y: -1)

    let tile = CGRect(x: 92, y: 92, width: 840, height: 840)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 190, cornerHeight: 190, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -13), blur: 35, color: color(0x08090B, alpha: 0.31))
    context.addPath(tilePath)
    context.setFillColor(color(0x262641))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tilePath)
    context.clip()
    let background = CGGradient(colorsSpace: rgb,
                                colors: [color(0x42425F), color(0x25253F)] as CFArray,
                                locations: [0, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 840, y: 95), end: CGPoint(x: 185, y: 890),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    let edge = CGPath(roundedRect: tile.insetBy(dx: 2, dy: 2),
                      cornerWidth: 188, cornerHeight: 188, transform: nil)
    context.addPath(edge)
    context.setStrokeColor(color(0xDDE4DE, alpha: 0.22))
    context.setLineWidth(4)
    context.strokePath()

    let frame = CGRect(x: 255, y: 325, width: 514, height: 374)
    let bezel = CGPath(roundedRect: frame, cornerWidth: 78, cornerHeight: 78, transform: nil)
    context.addPath(bezel)
    context.setStrokeColor(color(0xE3E3F3))
    context.setLineWidth(36)
    context.strokePath()

    context.setFillColor(color(0xBEB6EA))
    for (index, height) in [70, 148, 104].enumerated() {
        let x = CGFloat(417 + index * 74)
        let y = CGFloat(512 - height / 2)
        let bar = CGRect(x: x, y: y, width: 42, height: CGFloat(height))
        context.addPath(CGPath(roundedRect: bar, cornerWidth: 21, cornerHeight: 21, transform: nil))
        context.fillPath()
    }

    return context.makeImage()!
}

func writePNG(size: Int, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, render(size: size), nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.icns")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Recorder-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: iconset) }
for size in [16, 32, 128, 256, 512] {
    try writePNG(size: size, to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try writePNG(size: size * 2, to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { exit(iconutil.terminationStatus) }
try writePNG(size: 1024, to: output.deletingPathExtension().appendingPathExtension("png"))
