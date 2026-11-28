// Renders the app icon: an orange band pod whose screen shows a warm-white heart, on the app's warm ground.
// Palette matches Brand (App/Theme/BrandTheme.swift): ground #F6F1EB, action #E8552B, ink #2A2522.
// Usage: swift Tools/make-app-icon.swift Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
func capsule(_ r: CGRect) -> CGPath { CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil) }

// Opaque RGB (App Store icons must not have alpha); flipped so y grows downward.
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func vertical(_ top: UInt32, _ bottom: UInt32, in path: CGPath, from y0: CGFloat, to y1: CGFloat) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let g = CGGradient(colorsSpace: space, colors: [rgb(top), rgb(bottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

// Field: the warm ground, a touch lighter at the top.
vertical(0xFBF7F2, 0xEFE6DB, in: CGPath(rect: CGRect(x: 0, y: 0, width: size, height: size), transform: nil), from: 0, to: 1024)

// Strap: runs off both edges so it reads as a worn band, darker than the pod.
let strap = CGPath(roundedRect: CGRect(x: 397, y: -80, width: 230, height: 1184), cornerWidth: 60, cornerHeight: 60, transform: nil)
vertical(0xD8C8B8, 0xC6B3A1, in: strap, from: 0, to: 1024)
// Buckle holes below the pod.
ctx.setFillColor(rgb(0x9E8A77))
for y in [800, 880, 960] { ctx.fillEllipse(in: CGRect(x: 494, y: y, width: 36, height: 36)) }

// Pod with a soft offset shadow onto the strap.
let pod = CGRect(x: 182, y: 337, width: 660, height: 350)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 22), blur: 44, color: CGColor(srgbRed: 0.42, green: 0.24, blue: 0.14, alpha: 0.35))
ctx.addPath(capsule(pod))
ctx.setFillColor(rgb(0xE8552B))
ctx.fillPath()
ctx.restoreGState()
vertical(0xF2744A, 0xE04E22, in: capsule(pod), from: pod.minY, to: pod.maxY)

// Screen: warm dark glass inset.
let screen = pod.insetBy(dx: 40, dy: 38)
vertical(0x3A302B, 0x221C19, in: capsule(screen), from: screen.minY, to: screen.maxY)

// Heart = 45°-rotated square + two circles on its upper edges (exact union, single color).
// Its bounds run -0.854a…+0.707a around the square's centre, so nudge down to centre it optically.
let a: CGFloat = 138, cx = CGFloat(512), cy = screen.midY + 0.05 * a
ctx.setFillColor(rgb(0xFFF4EC))
ctx.saveGState()
ctx.translateBy(x: cx, y: cy)
ctx.rotate(by: .pi / 4)
ctx.fill(CGRect(x: -a / 2, y: -a / 2, width: a, height: a))
for (x, y) in [(-a / 2, 0), (0, -a / 2)] as [(CGFloat, CGFloat)] {
    ctx.fillEllipse(in: CGRect(x: x - a / 2, y: y - a / 2, width: a, height: a))
}
ctx.restoreGState()

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png")
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
precondition(CGImageDestinationFinalize(dest), "PNG write failed")
print("wrote \(out.path)")
