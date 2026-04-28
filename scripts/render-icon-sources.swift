import AppKit
import Foundation

let outputDirectory = CommandLine.arguments.dropFirst().first.map(URL.init(fileURLWithPath:)) ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let canvasSize = NSSize(width: 1024, height: 1024)

func writePNG(named name: String, draw: () -> Void) throws {
    let image = NSImage(size: canvasSize)
    image.lockFocus()
    NSColor.clear.setFill()
    NSRect(origin: .zero, size: canvasSize).fill()
    draw()
    image.unlockFocus()

    guard
        let tiff = image.tiffRepresentation,
        let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:])
    else {
        throw NSError(domain: "MermyIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unable to render \(name)"])
    }

    try png.write(to: outputDirectory.appendingPathComponent(name))
}

func drawWave(y: CGFloat, opacity: CGFloat, phase: CGFloat) {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 252, y: y))
    path.curve(
        to: NSPoint(x: 772, y: y + 10),
        controlPoint1: NSPoint(x: 380, y: y - 58 + phase),
        controlPoint2: NSPoint(x: 512, y: y + 74 - phase)
    )

    NSColor(calibratedRed: 0.92, green: 1.0, blue: 0.98, alpha: opacity).setStroke()
    path.lineCapStyle = .round
    path.lineWidth = 28
    path.stroke()
}

func drawGlyph() {
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -28)
    shadow.shadowBlurRadius = 34
    shadow.shadowColor = NSColor(calibratedRed: 0.02, green: 0.18, blue: 0.20, alpha: 0.32)

    NSGraphicsContext.saveGraphicsState()
    shadow.set()

    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center

    let font = NSFont.systemFont(ofSize: 448, weight: .black)
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor(calibratedRed: 0.94, green: 1.0, blue: 0.98, alpha: 1.0),
        .paragraphStyle: paragraph
    ]

    NSString(string: "M").draw(
        with: NSRect(x: 0, y: 278, width: canvasSize.width, height: 456),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: attributes
    )

    NSGraphicsContext.restoreGraphicsState()

    drawWave(y: 222, opacity: 0.95, phase: 0)
    drawWave(y: 174, opacity: 0.62, phase: 22)
}

func drawConnector(from start: NSPoint, to end: NSPoint) {
    let path = NSBezierPath()
    path.move(to: start)
    path.line(to: end)
    NSColor(calibratedWhite: 1.0, alpha: 0.70).setStroke()
    path.lineCapStyle = .round
    path.lineWidth = 24
    path.stroke()
}

func drawNode(center: NSPoint, radius: CGFloat, color: NSColor) {
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 14
    shadow.shadowColor = NSColor(calibratedRed: 0.02, green: 0.15, blue: 0.17, alpha: 0.25)

    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    color.setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
    NSGraphicsContext.restoreGraphicsState()
}

func drawNodes() {
    drawConnector(from: NSPoint(x: 232, y: 612), to: NSPoint(x: 342, y: 612))
    drawConnector(from: NSPoint(x: 682, y: 612), to: NSPoint(x: 792, y: 612))
    drawConnector(from: NSPoint(x: 232, y: 412), to: NSPoint(x: 342, y: 412))
    drawConnector(from: NSPoint(x: 682, y: 412), to: NSPoint(x: 792, y: 412))
    drawConnector(from: NSPoint(x: 512, y: 748), to: NSPoint(x: 512, y: 662))

    drawNode(center: NSPoint(x: 214, y: 612), radius: 54, color: NSColor(calibratedRed: 1.0, green: 0.96, blue: 0.72, alpha: 1.0))
    drawNode(center: NSPoint(x: 810, y: 612), radius: 54, color: NSColor(calibratedRed: 0.62, green: 1.0, blue: 0.94, alpha: 1.0))
    drawNode(center: NSPoint(x: 214, y: 412), radius: 54, color: NSColor(calibratedRed: 0.64, green: 0.80, blue: 1.0, alpha: 1.0))
    drawNode(center: NSPoint(x: 810, y: 412), radius: 54, color: NSColor(calibratedRed: 0.78, green: 0.66, blue: 1.0, alpha: 1.0))
    drawNode(center: NSPoint(x: 512, y: 778), radius: 46, color: NSColor(calibratedRed: 0.88, green: 1.0, blue: 0.98, alpha: 1.0))
}

func drawPreviewBackground() {
    NSColor(calibratedRed: 0.05882, green: 0.41961, blue: 0.45098, alpha: 1.0).setFill()
    NSRect(origin: .zero, size: canvasSize).fill()
}

try writePNG(named: "AppIconGlyph.png", draw: drawGlyph)
try writePNG(named: "AppIconNodes.png", draw: drawNodes)
try writePNG(named: "AppIconPreview.png") {
    drawPreviewBackground()
    drawGlyph()
    drawNodes()
}
