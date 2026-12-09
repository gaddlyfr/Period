#!/usr/bin/env swift
// Generuje ikonę aplikacji MacClass (czarne tło, fioletowy macclass z iskrami).
// Użycie: swift scripts/generate_icon.swift MacClass/Resources/Assets.xcassets/AppIcon.appiconset
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let violetLight = color(0xB79CFF)
let violetDeep = color(0x6A3CF0)
let accent = CGGradient(colorsSpace: colorSpace, colors: [violetLight, violetDeep] as CFArray, locations: [0, 1])!

/// Czteroramienna iskra.
func sparklePath(center: CGPoint, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let inner = radius * 0.18
    let points = [
        CGPoint(x: center.x, y: center.y + radius),
        CGPoint(x: center.x + radius, y: center.y),
        CGPoint(x: center.x, y: center.y - radius),
        CGPoint(x: center.x - radius, y: center.y),
    ]
    path.move(to: points[0])
    for index in 1...4 {
        let point = points[index % 4]
        path.addQuadCurve(to: point, control: CGPoint(
            x: center.x + (index % 2 == 1 ? inner : -inner) * (index <= 2 ? 1 : -1),
            y: center.y + (index <= 2 ? inner : -inner) * (index % 2 == 1 ? 1 : -1)
        ))
    }
    path.closeSubpath()
    return path
}

func drawIcon(size: Int) -> CGImage? {
    guard let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    context.setShouldAntialias(true)
    context.interpolationQuality = .high

    // Kształt ikony wg siatki macOS: 824×824 z marginesem 100 pt.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Cień pod ikoną.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: color(0x000000, 0.5))
    context.addPath(tilePath)
    context.setFillColor(color(0x000000))
    context.fillPath()
    context.restoreGState()

    // Tło: czerń z delikatnym gradientem.
    context.saveGState()
    context.addPath(tilePath)
    context.clip()
    let background = CGGradient(colorsSpace: colorSpace, colors: [color(0x0E0B14), color(0x000000)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Poświata akcentu.
    let glow = CGGradient(colorsSpace: colorSpace, colors: [color(0x7C3CFF, 0.5), color(0x4B1FA8, 0.0)] as CFArray, locations: [0, 1])!
    context.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 512), startRadius: 0, endCenter: CGPoint(x: 512, y: 512), endRadius: 430, options: [])
    context.restoreGState()

    // Obramowanie 1 px (w skali ikony).
    context.addPath(CGPath(roundedRect: tile.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
    context.setStrokeColor(color(0x2A1F45))
    context.setLineWidth(4)
    context.strokePath()

    // Fale dźwięku po bokach dzwonka.
    context.saveGState()
    context.setLineCap(.round)
    context.setShadow(offset: .zero, blur: 18, color: color(0x8B5CF6, 0.9))
    for (index, radius) in [CGFloat(250), 320].enumerated() {
        context.setStrokeColor(color(0xB79CFF, index == 0 ? 0.9 : 0.55))
        context.setLineWidth(index == 0 ? 22 : 18)
        context.addArc(center: CGPoint(x: 512, y: 540), radius: radius, startAngle: -.pi * 0.17, endAngle: .pi * 0.17, clockwise: false)
        context.strokePath()
        context.addArc(center: CGPoint(x: 512, y: 540), radius: radius, startAngle: .pi * 0.83, endAngle: .pi * 1.17, clockwise: false)
        context.strokePath()
    }
    context.restoreGState()

    // Kształt dzwonka.
    let bell = CGMutablePath()
    bell.move(to: CGPoint(x: 312, y: 372))
    bell.addCurve(to: CGPoint(x: 392, y: 600), control1: CGPoint(x: 372, y: 420), control2: CGPoint(x: 372, y: 520))
    bell.addCurve(to: CGPoint(x: 512, y: 742), control1: CGPoint(x: 405, y: 690), control2: CGPoint(x: 455, y: 742))
    bell.addCurve(to: CGPoint(x: 632, y: 600), control1: CGPoint(x: 569, y: 742), control2: CGPoint(x: 619, y: 690))
    bell.addCurve(to: CGPoint(x: 712, y: 372), control1: CGPoint(x: 652, y: 520), control2: CGPoint(x: 652, y: 420))
    bell.closeSubpath()

    // Poświata.
    context.saveGState()
    context.setShadow(offset: .zero, blur: 80, color: color(0x8B5CF6, 0.9))
    context.addPath(bell)
    context.setFillColor(color(0x6A3CF0))
    context.fillPath()
    context.restoreGState()

    // Wypełnienie gradientem + jaśniejsza lewa strona.
    context.saveGState()
    context.addPath(bell)
    context.clip()
    context.drawLinearGradient(accent, start: CGPoint(x: 400, y: 742), end: CGPoint(x: 640, y: 372), options: [])
    let shine = CGMutablePath()
    shine.move(to: CGPoint(x: 400, y: 410))
    shine.addCurve(to: CGPoint(x: 470, y: 690), control1: CGPoint(x: 430, y: 500), control2: CGPoint(x: 420, y: 640))
    shine.addLine(to: CGPoint(x: 498, y: 700))
    shine.addCurve(to: CGPoint(x: 440, y: 410), control1: CGPoint(x: 455, y: 640), control2: CGPoint(x: 470, y: 500))
    shine.closeSubpath()
    context.addPath(shine)
    context.setFillColor(color(0xFFFFFF, 0.28))
    context.fillPath()
    context.restoreGState()
    context.addPath(bell)
    context.setStrokeColor(color(0xE9E0FF, 0.6))
    context.setLineWidth(5)
    context.strokePath()

    // Uchwyt, obręcz i serce dzwonka.
    context.addEllipse(in: CGRect(x: 482, y: 730, width: 60, height: 60))
    context.setFillColor(color(0xC9B3FF))
    context.fillPath()
    let rim = CGPath(roundedRect: CGRect(x: 280, y: 330, width: 464, height: 58), cornerWidth: 29, cornerHeight: 29, transform: nil)
    context.addPath(rim)
    context.setFillColor(color(0xE9E0FF))
    context.fillPath()
    context.saveGState()
    context.setShadow(offset: .zero, blur: 24, color: color(0x9D6BFF, 1))
    context.addEllipse(in: CGRect(x: 462, y: 238, width: 100, height: 100))
    context.setFillColor(color(0xB79CFF))
    context.fillPath()
    context.restoreGState()

    // Iskry.
    func sparkle(_ center: CGPoint, _ radius: CGFloat, _ alpha: CGFloat) {
        context.saveGState()
        context.setShadow(offset: .zero, blur: radius * 0.7, color: color(0xA98BFF, 0.95))
        context.addPath(sparklePath(center: center, radius: radius))
        context.setFillColor(color(0xF6F0FF, alpha))
        context.fillPath()
        context.restoreGState()
    }
    sparkle(CGPoint(x: 770, y: 790), 58, 1)
    sparkle(CGPoint(x: 260, y: 780), 30, 0.85)
    sparkle(CGPoint(x: 800, y: 250), 24, 0.75)

    return context.makeImage()
}

let entries: [(points: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
var images: [[String: String]] = []

for entry in entries {
    let pixels = entry.points * entry.scale
    let name = "icon_\(entry.points)x\(entry.points)\(entry.scale == 2 ? "@2x" : "").png"
    let url = outputDirectory.appending(path: name)
    guard let image = drawIcon(size: pixels),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Nie udało się wygenerować \(name)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Zapis \(name) nie powiódł się") }
    images.append(["idiom": "mac", "scale": "\(entry.scale)x", "size": "\(entry.points)x\(entry.points)", "filename": name])
}

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: outputDirectory.appending(path: "Contents.json"))
print("Wygenerowano \(images.count) plików ikony w \(outputDirectory.path)")
