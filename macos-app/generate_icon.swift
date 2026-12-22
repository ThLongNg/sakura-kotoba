import Cocoa

// Generates a pastel Liquid Glass Sakura macOS app icon PNG (1024x1024)
let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}

let rect = CGRect(x: 0, y: 0, width: size, height: size)
let insetRect = rect.insetBy(dx: 64, dy: 64)
let cornerRadius: CGFloat = 210

// macOS squircle-like rounded background
let bgPath = CGPath(roundedRect: insetRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()

// Soft sakura liquid glass gradient
let colors = [
    CGColor(red: 1.00, green: 0.94, blue: 0.97, alpha: 1.0),
    CGColor(red: 0.99, green: 0.78, blue: 0.87, alpha: 1.0),
    CGColor(red: 0.93, green: 0.45, blue: 0.66, alpha: 1.0)
] as CFArray
let locs: [CGFloat] = [0.0, 0.55, 1.0]
if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locs) {
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: 120, y: 940),
        end: CGPoint(x: 900, y: 80),
        options: []
    )
}

// Luminous liquid specular orb top-left
let glowColors = [
    CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.78),
    CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
] as CFArray
if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 1]) {
    ctx.drawRadialGradient(
        radial,
        startCenter: CGPoint(x: 300, y: 760),
        startRadius: 20,
        endCenter: CGPoint(x: 340, y: 720),
        endRadius: 420,
        options: []
    )
}

// Draw translucent glass card in center
let cardRect = CGRect(x: 212, y: 212, width: 600, height: 600)
let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 130, cornerHeight: 130, transform: nil)
ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.45))
ctx.addPath(cardPath)
ctx.fillPath()
ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.92))
ctx.setLineWidth(10)
ctx.addPath(cardPath)
ctx.strokePath()

// Draw 5-petal stylized Sakura flower inside the glass tile
ctx.saveGState()
ctx.translateBy(x: 512, y: 512)
for i in 0..<5 {
    ctx.saveGState()
    let angle = CGFloat(i) * (2.0 * .pi / 5.0) + .pi / 10.0
    ctx.rotate(by: angle)
    let petal = CGMutablePath()
    petal.move(to: CGPoint(x: 0, y: 22))
    petal.addCurve(to: CGPoint(x: 78, y: 170), control1: CGPoint(x: 68, y: 50), control2: CGPoint(x: 105, y: 120))
    petal.addLine(to: CGPoint(x: 18, y: 188))
    petal.addLine(to: CGPoint(x: 0, y: 158))
    petal.addLine(to: CGPoint(x: -18, y: 188))
    petal.addLine(to: CGPoint(x: -78, y: 170))
    petal.addCurve(to: CGPoint(x: 0, y: 22), control1: CGPoint(x: -105, y: 120), control2: CGPoint(x: -68, y: 50))
    petal.closeSubpath()

    ctx.addPath(petal)
    ctx.setFillColor(CGColor(red: 0.92, green: 0.34, blue: 0.58, alpha: 0.88))
    ctx.fillPath()

    ctx.addPath(petal)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.92, blue: 0.96, alpha: 0.85))
    ctx.setLineWidth(5)
    ctx.strokePath()
    ctx.restoreGState()
}
// Flower center
ctx.setFillColor(CGColor(red: 1.0, green: 0.95, blue: 0.78, alpha: 1.0))
ctx.fillEllipse(in: CGRect(x: -36, y: -36, width: 72, height: 72))
ctx.restoreGState()

// Outer glass rim highlight
ctx.restoreGState()
ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.72))
ctx.setLineWidth(8)
ctx.addPath(bgPath)
ctx.strokePath()

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
if let image = ctx.makeImage() {
    let rep = NSBitmapImageRep(cgImage: image)
    if let pngData = rep.representation(using: .png, properties: [:]) {
        try? pngData.write(to: URL(fileURLWithPath: outPath))
    }
}
