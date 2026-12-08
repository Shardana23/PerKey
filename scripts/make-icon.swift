#!/usr/bin/env swift
// Renders the PerKey app icon (a keyboard silhouette on a rounded gradient)
// into AppIcon.iconset and produces Resources/AppIcon.icns.
import AppKit

let outputDirectory = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "build/AppIcon.iconset"

let size = CGFloat(1024)
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

// Background
let canvas = NSRect(x: 0, y: 0, width: size, height: size)
let rounded = NSBezierPath(
    roundedRect: canvas.insetBy(dx: 52, dy: 52),
    xRadius: 190,
    yRadius: 190
)
let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.20, green: 0.48, blue: 0.98, alpha: 1),
    NSColor(srgbRed: 0.07, green: 0.23, blue: 0.62, alpha: 1),
])!
gradient.draw(in: rounded, angle: -90)

// Subtle highlight
NSColor(white: 1, alpha: 0.10).setFill()
NSBezierPath(
    roundedRect: NSRect(x: 96, y: 470, width: 832, height: 380),
    xRadius: 160,
    yRadius: 160
).fill()

// Keyboard silhouette from SF Symbols
if let symbol = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil) {
    let configuration = NSImage.SymbolConfiguration(pointSize: 560, weight: .regular)
    if let configured = symbol.withSymbolConfiguration(configuration) {
        let symbolSize = configured.size
        let tinted = NSImage(size: symbolSize)
        tinted.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: symbolSize).fill()
        configured.draw(in: NSRect(origin: .zero, size: symbolSize),
                        from: .zero, operation: .destinationIn, fraction: 1.0)
        tinted.unlockFocus()

        let targetWidth: CGFloat = 620
        let scale = targetWidth / symbolSize.width
        let drawSize = NSSize(width: symbolSize.width * scale, height: symbolSize.height * scale)
        let origin = NSPoint(
            x: (size - drawSize.width) / 2,
            y: (size - drawSize.height) / 2 - 8
        )
        tinted.draw(in: NSRect(origin: origin, size: drawSize))
    }
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("cannot render icon\n".data(using: .utf8)!)
    exit(1)
}

let directory = URL(fileURLWithPath: outputDirectory)
try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let master = directory.appendingPathComponent("icon_1024.png")
try png.write(to: master)

let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, pixels) in sizes {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
    task.arguments = [
        "-z", "\(pixels)", "\(pixels)",
        master.path,
        "--out", directory.appendingPathComponent("\(name).png").path,
    ]
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
}
try? FileManager.default.removeItem(at: master)

print(directory.path)
