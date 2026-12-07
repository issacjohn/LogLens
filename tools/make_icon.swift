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

// Rounded square background with a deep blue gradient and a soft glow.
let square = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: canvas, height: canvas),
                          xRadius: 228, yRadius: 228)
square.addClip()
let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.08, green: 0.30, blue: 0.78, alpha: 1),
    NSColor(srgbRed: 0.02, green: 0.07, blue: 0.19, alpha: 1),
])!
gradient.draw(in: NSRect(x: 0, y: 0, width: canvas, height: canvas), angle: -55)

// The lens and the log lines it magnifies.
let lensCenter = NSPoint(x: 620, y: 520)
let lensRadius: CGFloat = 205
let lensRect = NSRect(x: lensCenter.x - lensRadius, y: lensCenter.y - lensRadius,
                      width: lensRadius * 2, height: lensRadius * 2)
let glass = NSColor(srgbRed: 0.85, green: 0.93, blue: 1.00, alpha: 1)

context.saveGState()
let lensShadow = NSShadow()
lensShadow.shadowColor = NSColor(white: 0, alpha: 0.32)
lensShadow.shadowBlurRadius = 30
lensShadow.shadowOffset = NSSize(width: 0, height: -16)
lensShadow.set()
NSColor(srgbRed: 0.10, green: 0.30, blue: 0.70, alpha: 0.55).setFill()
NSBezierPath(ovalIn: lensRect).fill()
context.restoreGState()

context.saveGState()
NSBezierPath(ovalIn: lensRect).addClip()
func bar(x: CGFloat, y: CGFloat, width: CGFloat, alpha: CGFloat) {
    let rect = NSRect(x: x, y: y, width: width, height: 46)
    NSColor(white: 1, alpha: alpha).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 23, yRadius: 23).fill()
}
bar(x: 450, y: 608, width: 300, alpha: 0.96)
bar(x: 450, y: 518, width: 225, alpha: 0.74)
bar(x: 450, y: 428, width: 150, alpha: 0.52)
// A small diagnostic dot at the end of the newest line.
NSColor(srgbRed: 1.00, green: 0.69, blue: 0.13, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 714, y: 606, width: 44, height: 44)).fill()
context.restoreGState()

NSColor(white: 1, alpha: 0.96).setStroke()
let ring = NSBezierPath(ovalIn: lensRect)
ring.lineWidth = 54
ring.stroke()

// A soft highlight on the top-left of the ring.
let highlight = NSBezierPath()
highlight.appendArc(withCenter: lensCenter, radius: lensRadius - 4,
                    startAngle: 105, endAngle: 190, clockwise: false)
highlight.lineWidth = 14
highlight.lineCapStyle = .round
NSColor(white: 1, alpha: 0.30).setStroke()
highlight.stroke()

// Handle.
let handle = NSBezierPath()
handle.move(to: NSPoint(x: 782, y: 366))
handle.line(to: NSPoint(x: 882, y: 252))
handle.lineWidth = 66
handle.lineCapStyle = .round
NSColor(white: 1, alpha: 0.96).setStroke()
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
