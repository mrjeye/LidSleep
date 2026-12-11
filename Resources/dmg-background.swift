import AppKit

guard CommandLine.arguments.count == 3,
      let artwork = NSImage(contentsOfFile: CommandLine.arguments[1]) else {
    fatalError("Expected artwork and output paths")
}

let width = 640
let height = 360
let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { bounds in
    artwork.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)

    let cyan = NSColor(srgbRed: 0.42, green: 0.91, blue: 1, alpha: 1)
    let pale = NSColor(srgbRed: 0.79, green: 0.86, blue: 0.93, alpha: 1)
    func text(_ value: String, y: CGFloat, font: NSFont, color: NSColor) {
        let string = NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: color])
        string.draw(at: NSPoint(x: (bounds.width - string.size().width) / 2, y: y))
    }

    text("安装 LidSleep", y: 40, font: .systemFont(ofSize: 30, weight: .bold), color: .white)
    text("将 LidSleep 拖到 Applications", y: 88, font: .systemFont(ofSize: 16, weight: .medium), color: pale)

    for center in [CGFloat(160), 480] {
        let panel = NSBezierPath(roundedRect: NSRect(x: center - 81, y: 142, width: 162, height: 154),
                                xRadius: 24, yRadius: 24)
        cyan.withAlphaComponent(0.07).setFill()
        panel.fill()
        cyan.withAlphaComponent(0.25).setStroke()
        panel.lineWidth = 1
        panel.stroke()

        let labelPlate = NSBezierPath(roundedRect: NSRect(x: center - 70, y: 256, width: 140, height: 26),
                                      xRadius: 13, yRadius: 13)
        pale.setFill()
        labelPlate.fill()
    }

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 271, y: 207))
    arrow.line(to: NSPoint(x: 369, y: 207))
    arrow.move(to: NSPoint(x: 352, y: 190))
    arrow.line(to: NSPoint(x: 369, y: 207))
    arrow.line(to: NSPoint(x: 352, y: 224))
    cyan.setStroke()
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.stroke()
    return true
}

let size = NSSize(width: width, height: height)
let output = URL(fileURLWithPath: CommandLine.arguments[2])
for scale in [1, 2] {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("Could not allocate DMG background")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: width * scale, height: height * scale))
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue]) else {
        fatalError("Could not render DMG background")
    }
    try data.write(to: output.appendingPathComponent("Install-\(scale)x.tiff"))
}
