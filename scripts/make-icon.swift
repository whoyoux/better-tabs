// Turns assets/icon.svg into assets/AppIcon.icns. Run it after changing the drawing:
//   swift scripts/make-icon.swift
//
// There are no 16 and 32 pixel versions on purpose. macOS 27 does not recognize the shape of the icon in them and puts
// them on a grey tile. Without them it scales down a larger one, which looks right.
import AppKit

let folder = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(ProcessInfo.processInfo.processIdentifier).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

for points in [128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        guard let image = NSImage(contentsOfFile: "assets/icon.svg"), let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { fatalError("Run this from the root of the repository.") }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["--convert", "icns", "--output", "assets/AppIcon.icns", folder.path()]
try iconutil.run()
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: folder)
print(iconutil.terminationStatus == 0 ? "Wrote assets/AppIcon.icns" : "iconutil failed")
exit(iconutil.terminationStatus)
