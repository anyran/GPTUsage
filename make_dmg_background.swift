import AppKit

guard CommandLine.arguments.count == 2 else {
    fputs("usage: make_dmg_background <output.png>\n", stderr)
    exit(2)
}

let size = NSSize(width: 760, height: 460)
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size.width),
    pixelsHigh: Int(size.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bitmapFormat: .alphaFirst,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
defer { NSGraphicsContext.restoreGraphicsState() }

let bounds = NSRect(origin: .zero, size: size)
let background = NSGradient(colors: [
    NSColor(calibratedRed: 0.96, green: 0.98, blue: 1.0, alpha: 1),
    NSColor(calibratedRed: 0.88, green: 0.93, blue: 1.0, alpha: 1)
])!
background.draw(in: bounds, angle: -28)

let context = NSGraphicsContext.current?.cgContext
context?.saveGState()
context?.setFillColor(NSColor.white.withAlphaComponent(0.28).cgColor)
context?.fillEllipse(in: CGRect(x: 530, y: 300, width: 290, height: 290))
context?.setFillColor(NSColor(calibratedRed: 0.32, green: 0.42, blue: 0.95, alpha: 0.07).cgColor)
context?.fillEllipse(in: CGRect(x: -110, y: -120, width: 330, height: 330))
context?.restoreGState()

let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 28, weight: .semibold),
    .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 0.92)
]
let subtitleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 15, weight: .regular),
    .foregroundColor: NSColor(calibratedWhite: 0.22, alpha: 0.72)
]
let hintAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 15, weight: .medium),
    .foregroundColor: NSColor(calibratedRed: 0.16, green: 0.28, blue: 0.72, alpha: 0.86)
]

("GPT Usage" as NSString).draw(in: NSRect(x: 36, y: 378, width: 400, height: 42), withAttributes: titleAttributes)
("ChatGPT 用量状态栏指示器" as NSString).draw(in: NSRect(x: 38, y: 350, width: 420, height: 26), withAttributes: subtitleAttributes)
("将左侧应用拖入右侧 Applications 文件夹" as NSString).draw(in: NSRect(x: 170, y: 48, width: 420, height: 26), withAttributes: hintAttributes)

context?.saveGState()
context?.setStrokeColor(NSColor(calibratedRed: 0.23, green: 0.35, blue: 0.82, alpha: 0.7).cgColor)
context?.setLineWidth(3)
context?.setLineCap(.round)
context?.move(to: CGPoint(x: 290, y: 218))
context?.addLine(to: CGPoint(x: 472, y: 218))
context?.strokePath()
context?.move(to: CGPoint(x: 472, y: 218))
context?.addLine(to: CGPoint(x: 452, y: 232))
context?.move(to: CGPoint(x: 472, y: 218))
context?.addLine(to: CGPoint(x: 452, y: 204))
context?.strokePath()
context?.restoreGState()

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
guard
    let png = bitmap.representation(using: .png, properties: [:])
else {
    fputs("failed to encode background\n", stderr)
    exit(1)
}
try png.write(to: outputURL)
