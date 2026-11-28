// Captioned App Store screenshots: swift Tools/make-store-screenshots.swift AppStore/screenshots
// Reads NN-name.jpg simulator captures, writes AppStore/screenshots/captioned/NN-name.jpg at the same 1320×2868 size.
import AppKit

let captions = [
    "01-home": "Your band's data,\nin Apple Health",
    "02-sync": "13 kinds of data,\nsynced in one tap",
    "03-settings": "Set it up once.\nIt keeps syncing.",
]
let dir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppStore/screenshots")
let out = dir.appendingPathComponent("captioned")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let size = CGSize(width: 1320, height: 2868)
let brand = NSColor(srgbRed: 0xE8 / 255, green: 0x55 / 255, blue: 0x2B / 255, alpha: 1)

for (name, caption) in captions.sorted(by: { $0.key < $1.key }) {
    guard let shot = NSImage(contentsOf: dir.appendingPathComponent("\(name).jpg")) else { fatalError("missing \(name).jpg") }
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    brand.setFill()
    CGRect(origin: .zero, size: size).fill()

    // Caption block, top 560 px (AppKit origin is bottom-left).
    let para = NSMutableParagraphStyle()
    para.alignment = .center
    para.lineSpacing = 8
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 112, weight: .bold),
                                                .foregroundColor: NSColor.white, .paragraphStyle: para]
    let text = NSAttributedString(string: caption, attributes: attrs)
    let th = text.boundingRect(with: CGSize(width: 1160, height: 600), options: .usesLineFragmentOrigin).height
    text.draw(in: CGRect(x: 80, y: size.height - 120 - th - (440 - th) / 2, width: 1160, height: th))

    // App screen, scaled to fit below the caption, rounded like the device display, with a soft shadow.
    let h: CGFloat = size.height - 560 - 110, w = h * size.width / size.height
    let frame = CGRect(x: (size.width - w) / 2, y: 110, width: w, height: h)
    let clip = NSBezierPath(roundedRect: frame, xRadius: 92, yRadius: 92)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 60
    shadow.shadowOffset = CGSize(width: 0, height: -20)
    shadow.set()
    NSColor.white.setFill()
    clip.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    clip.addClip()
    shot.draw(in: frame)
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.current = nil
    let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])!
    try jpg.write(to: out.appendingPathComponent("\(name).jpg"))
    print("wrote captioned/\(name).jpg")
}
