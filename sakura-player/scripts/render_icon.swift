import Cocoa
import CoreGraphics

// Renders a precision Apple macOS Sequoia/IINA-grade app icon for Sakura Player:
// - Continuous macOS squircle (~10% inset margin per Apple HIG)
// - Deep obsidian-charcoal to subtle twilight-plum surface gradient with top glass rim highlight
// - Minimalist cinema Play triangle sculpted with soft frosted pearl-sakura translucency,
//   gentle curved inner refraction lens, and delicate studio shadow (ZERO text, ZERO clutter).

func makeSquirclePath(rect: CGRect, radius: CGFloat) -> CGPath {
    return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).cgPathCompat
}

extension NSBezierPath {
    var cgPathCompat: CGPath {
        let path = CGMutablePath()
        var points = [NSPoint](repeating: .zero, count: 3)
        for i in 0..<elementCount {
            let type = element(at: i, associatedPoints: &points)
            switch type {
            case .moveTo: path.move(to: points[0])
            case .lineTo: path.addLine(to: points[0])
            case .curveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .cubicCurveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo: path.addQuadCurve(to: points[1], control: points[0])
            case .closePath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
}

func makeRoundedPlayPath(center: CGPoint, size: CGFloat, cornerRadius: CGFloat) -> CGPath {
    // Equilateral-ish balanced cinema play triangle shifted slightly right (+4% optical center)
    let cx = center.x + size * 0.055
    let cy = center.y
    let p1 = CGPoint(x: cx - size * 0.42, y: cy + size * 0.48) // top-left
    let p2 = CGPoint(x: cx + size * 0.50, y: cy)               // right tip
    let p3 = CGPoint(x: cx - size * 0.42, y: cy - size * 0.48) // bottom-left

    let pts = [p1, p2, p3]
    let path = CGMutablePath()
    for i in 0..<3 {
        let prev = pts[(i + 2) % 3]
        let curr = pts[i]
        let next = pts[(i + 1) % 3]
        let v1 = CGPoint(x: prev.x - curr.x, y: prev.y - curr.y)
        let v2 = CGPoint(x: next.x - curr.x, y: next.y - curr.y)
        let l1 = hypot(v1.x, v1.y)
        let l2 = hypot(v2.x, v2.y)
        let a = CGPoint(x: curr.x + v1.x / l1 * cornerRadius, y: curr.y + v1.y / l1 * cornerRadius)
        let b = CGPoint(x: curr.x + v2.x / l2 * cornerRadius, y: curr.y + v2.y / l2 * cornerRadius)
        if i == 0 {
            path.move(to: a)
        } else {
            path.addLine(to: a)
        }
        path.addQuadCurve(to: b, control: curr)
    }
    path.closeSubpath()
    return path
}

func renderIcon(size: Int, outputPath: String) {
    let s = CGFloat(size)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { exit(1) }

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // Apple macOS HIG icon grid: 824x824 squircle centered inside 1024x1024 (100px margin)
    let inset = s * (100.0 / 1024.0)
    let tileRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerR = tileRect.width * 0.225
    let squircle = makeSquirclePath(rect: tileRect, radius: cornerR)

    // 1. Subtle ground shadow beneath squircle
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.036, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42))
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clip inside squircle for multi-layered Apple glass surface
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Base rich obsidian-slate to deep twilight gradient (refined cinema aesthetic, like Apple TV / IINA)
    let bgColors = [
        CGColor(red: 0.165, green: 0.155, blue: 0.205, alpha: 1.0), // top slate-plum
        CGColor(red: 0.095, green: 0.095, blue: 0.125, alpha: 1.0), // mid obsidian
        CGColor(red: 0.055, green: 0.052, blue: 0.072, alpha: 1.0), // deep base
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: s * 0.5, y: tileRect.maxY),
            end: CGPoint(x: s * 0.5, y: tileRect.minY),
            options: []
        )
    }

    // Subtle soft sakura atmospheric glow behind the lens (very understated!)
    let glowColors = [
        CGColor(red: 0.94, green: 0.52, blue: 0.69, alpha: 0.28),
        CGColor(red: 0.85, green: 0.36, blue: 0.58, alpha: 0.10),
        CGColor(red: 0.85, green: 0.36, blue: 0.58, alpha: 0.0),
    ] as CFArray
    if let glowGrad = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 0.5, 1.0]) {
        ctx.drawRadialGradient(
            glowGrad,
            startCenter: CGPoint(x: s * 0.54, y: s * 0.54),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.52, y: s * 0.50),
            endRadius: tileRect.width * 0.52,
            options: []
        )
    }

    // Precision outer circular cinema lens ring (subtle frosted hairline like QuickTime / camera lens)
    let ringR = tileRect.width * 0.355
    let ringRect = CGRect(x: s * 0.5 - ringR, y: s * 0.5 - ringR, width: ringR * 2, height: ringR * 2)
    ctx.saveGState()
    let ringFillColors = [
        CGColor(red: 1.0, green: 0.92, blue: 0.96, alpha: 0.11),
        CGColor(red: 1.0, green: 0.85, blue: 0.92, alpha: 0.03),
    ] as CFArray
    ctx.addEllipse(in: ringRect)
    ctx.clip()
    if let rfGrad = CGGradient(colorsSpace: cs, colors: ringFillColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            rfGrad,
            start: CGPoint(x: s * 0.5, y: ringRect.maxY),
            end: CGPoint(x: s * 0.5, y: ringRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Crisp hairline specular ring stroke
    ctx.saveGState()
    ctx.addEllipse(in: ringRect)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.88, blue: 0.94, alpha: 0.22))
    ctx.setLineWidth(s * 0.0045)
    ctx.strokePath()
    ctx.restoreGState()

    // Subtle secondary petal-arc accent tucked softly behind play triangle
    ctx.saveGState()
    let petalPath = CGMutablePath()
    let pCenter = CGPoint(x: s * 0.45, y: s * 0.52)
    petalPath.move(to: CGPoint(x: pCenter.x - s * 0.12, y: pCenter.y + s * 0.17))
    petalPath.addCurve(
        to: CGPoint(x: pCenter.x + s * 0.14, y: pCenter.y - s * 0.15),
        control1: CGPoint(x: pCenter.x + s * 0.10, y: pCenter.y + s * 0.22),
        control2: CGPoint(x: pCenter.x + s * 0.22, y: pCenter.y + s * 0.02)
    )
    petalPath.addCurve(
        to: CGPoint(x: pCenter.x - s * 0.12, y: pCenter.y + s * 0.17),
        control1: CGPoint(x: pCenter.x - s * 0.04, y: pCenter.y - s * 0.18),
        control2: CGPoint(x: pCenter.x - s * 0.19, y: pCenter.y + s * 0.00)
    )
    petalPath.closeSubpath()
    ctx.addPath(petalPath)
    ctx.setFillColor(CGColor(red: 0.95, green: 0.50, blue: 0.68, alpha: 0.22))
    ctx.fillPath()
    ctx.restoreGState()

    // 3. Sculpted Frosted Pearl-Sakura Cinema Play Triangle
    let playPath = makeRoundedPlayPath(center: CGPoint(x: s * 0.5, y: s * 0.5), size: tileRect.width * 0.42, cornerRadius: s * 0.046)

    // Soft elevated drop shadow behind play symbol
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.016), blur: s * 0.04, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.50))
    ctx.addPath(playPath)
    ctx.setFillColor(CGColor(red: 0.98, green: 0.85, blue: 0.91, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Pearl-white to delicate sakura-rose gradient inside play symbol
    ctx.saveGState()
    ctx.addPath(playPath)
    ctx.clip()
    let playColors = [
        CGColor(red: 1.00, green: 0.98, blue: 0.99, alpha: 1.0), // pearl highlight top
        CGColor(red: 0.99, green: 0.84, blue: 0.91, alpha: 1.0), // soft blossom mid
        CGColor(red: 0.93, green: 0.54, blue: 0.71, alpha: 1.0), // refined rose bottom
    ] as CFArray
    if let pGrad = CGGradient(colorsSpace: cs, colors: playColors, locations: [0.0, 0.48, 1.0]) {
        ctx.drawLinearGradient(
            pGrad,
            start: CGPoint(x: s * 0.36, y: s * 0.72),
            end: CGPoint(x: s * 0.68, y: s * 0.30),
            options: []
        )
    }
    // Inner top-left specular glass sheen
    ctx.addPath(playPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.65))
    ctx.setLineWidth(s * 0.008)
    ctx.strokePath()
    ctx.restoreGState()

    // 4. Inner glass bevel rim around squircle (Apple Sequoia signature)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.95, blue: 0.98, alpha: 0.20))
    ctx.setLineWidth(s * 0.005)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState() // end squircle clip

    guard let cgImg = ctx.makeImage() else { exit(1) }
    let rep = NSBitmapImageRep(cgImage: cgImg)
    guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
    try! png.write(to: URL(fileURLWithPath: outputPath))
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "app_icon.png"
renderIcon(size: 1024, outputPath: out)
print("RENDERED:", out)
