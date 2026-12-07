import AppKit
import Foundation

/// Draws the LogLens icon and writes an .icns. Used when actool (Xcode) is
/// not available. A magnifier over log lines on the app's blue.
///   swift tools/make_icon.swift Resources/AppIcon.icns

let output = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Resources/AppIcon.icns"
let master = 1024
let canvas = CGFloat(master)

let image = NSImage(size: NSSize(width: canvas, height: canvas))
image.lockFocus()
guard let context = NSGraphicsContext.current?.cgContext else {
    fputs("no graphics context\n", stderr)
    exit(1)
}

// Rounded square background with a blue gradient.
let square = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: canvas, height: canvas),
                          xRadius: 228, yRadius: 228)
square.addClip()
let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.23, green: 0.55, blue: 1.00, alpha: 1),
    NSColor(srgbRed: 0.02, green: 0.27, blue: 0.80, alpha: 1),
])!
gradient.draw(in: NSRect(x: 0, y: 0, width: canvas, height: canvas), angle: -55)

// A soft highlight in the top-left corner.
let highlight = NSGradient(colors: [
    NSColor(white: 1, alpha: 0.22),
    NSColor(white: 1, alpha: 0),
])!
highlight.draw(in: NSBezierPath(ovalIn: NSRect(x: -160, y: 560, width: 760, height: 760)),
               relativeCenterPosition: .zero)

// Log lines.
func bar(x: CGFloat, y: CGFloat, width: CGFloat, alpha: CGFloat) {
    let rect = NSRect(x: x, y: y, width: width, height: 46)
    NSColor(white: 1, alpha: alpha).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 23, yRadius: 23).fill()
}
bar(x: 210, y: 660, width: 430, alpha: 0.95)
bar(x: 210, y: 566, width: 330, alpha: 0.80)
bar(x: 210, y: 472, width: 250, alpha: 0.62)
bar(x: 210, y: 378, width: 190, alpha: 0.45)

// Magnifier lens.
let lensCenter = NSPoint(x: 660, y: 500)
let lensRadius: CGFloat = 176
let lensRect = NSRect(x: lensCenter.x - lensRadius, y: lensCenter.y - lensRadius,
                      width: lensRadius * 2, height: lensRadius * 2)

context.saveGState()
let shadow = NSShadow()
shadow.shadowColor = NSColor(white: 0, alpha: 0.25)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -14)
shadow.set()
NSColor(white: 1, alpha: 0.13).setFill()
NSBezierPath(ovalIn: lensRect).fill()
context.restoreGState()

NSColor.white.setStroke()
let ring = NSBezierPath(ovalIn: lensRect)
ring.lineWidth = 52
ring.stroke()

// Handle.
let handle = NSBezierPath()
handle.move(to: NSPoint(x: 788, y: 372))
handle.line(to: NSPoint(x: 878, y: 268))
handle.lineWidth = 62
handle.lineCapStyle = .round
NSColor.white.setStroke()
handle.stroke()

image.unlockFocus()

// Write the PNG, then ask iconutil to pack every size.
guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("could not render the icon\n", stderr)
    exit(1)
}
let work = FileManager.default.temporaryDirectory.appendingPathComponent("LogLensIcon-\(UUID().uuidString)")
let iconset = work.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let masterPNG = work.appendingPathComponent("master.png")
try png.write(to: masterPNG)

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]
for (size, name) in sizes {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
    task.arguments = ["-z", "\(size)", "\(size)", masterPNG.path,
                      "--out", iconset.appendingPathComponent(name).path]
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output]
try iconutil.run()
iconutil.waitUntilExit()
if iconutil.terminationStatus != 0 {
    fputs("iconutil failed\n", stderr)
    exit(1)
}
print("wrote \(output)")
