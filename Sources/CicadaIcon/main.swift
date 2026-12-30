import AppKit

let orange = NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 1)
let ink = NSColor(srgbRed: 0.082, green: 0.09, blue: 0.11, alpha: 1)

/// Sori 앱 전용 커스텀 벡터 아이콘 렌더러
/// - 딥 미드나잇 슬레이트 배경 + 민트/시안 5-바 어쿠스틱 웨이브폼 + 은은한 유리 광택
enum CicadaLogo {
    static let orange = rgb(0x2DD4BF)
    static let ink = rgb(0x0F172A)
    static let white = CGColor(gray: 1, alpha: 1)

    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
    static func gradient(_ stops: [(UInt32, CGFloat)], at locations: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { rgb($0.0, $0.1) } as CFArray,
                   locations: locations)!
    }

    static func drawIcon(_ c: CGContext, unit: CGFloat) {
        c.saveGState()
        c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 100, height: 100), cornerWidth: 23, cornerHeight: 23, transform: nil))
        c.clip()

        // 딥 슬레이트-인디고 배경 그라데이션
        c.drawLinearGradient(gradient([(0x0F172A, 1), (0x1E293B, 1), (0x0B1120, 1)], at: [0, 0.55, 1]),
                             start: .zero, end: CGPoint(x: 100, y: 100), options: [])
        // 중앙 은은한 시안 글로우
        c.drawRadialGradient(gradient([(0x14B8A6, 0.28), (0x38BDF8, 0.08), (0x0F172A, 0)], at: [0, 0.5, 1]),
                             startCenter: CGPoint(x: 50, y: 50), startRadius: 4,
                             endCenter: CGPoint(x: 50, y: 50), endRadius: 52, options: [])
        // 상단 미세 유리 하이라이트
        c.drawLinearGradient(gradient([(0xFFFFFF, 0.14), (0xFFFFFF, 0)], at: [0, 1]),
                             start: .zero, end: CGPoint(x: 0, y: 42), options: [])

        // 은은한 외곽 음파 링
        c.setStrokeColor(rgb(0x38BDF8, 0.18))
        c.setLineWidth(1.5)
        c.addEllipse(in: CGRect(x: 14, y: 14, width: 72, height: 72))
        c.strokePath()

        // 5-바 어쿠스틱 웨이브폼 (Sori 상징)
        let bars: [(x: CGFloat, h: CGFloat)] = [
            (24, 22), (37, 42), (50, 56), (63, 38), (76, 20)
        ]
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: 1.5 * unit), blur: 5 * unit, color: rgb(0x2DD4BF, 0.45))
        let wavePath = CGMutablePath()
        for bar in bars {
            let rect = CGRect(x: bar.x - 4.2, y: 50 - bar.h / 2, width: 8.4, height: bar.h)
            wavePath.addRoundedRect(in: rect, cornerWidth: 4.2, cornerHeight: 4.2)
        }
        c.addPath(wavePath)
        c.clip()
        c.drawLinearGradient(gradient([(0x5EEAD4, 1), (0x2DD4BF, 1), (0x38BDF8, 1)], at: [0, 0.5, 1]),
                             start: CGPoint(x: 20, y: 20), end: CGPoint(x: 80, y: 80), options: [])
        c.restoreGState()

        c.restoreGState()
    }
}

func render(_ px: Int, dev: Bool, ios: Bool = false) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let body = ios ? NSRect(x: -80 * s, y: -80 * s, width: 1184 * s, height: 1184 * s) : NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let squircle = ios ? NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024 * s, height: 1024 * s))
        : NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)
    if !ios {
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 20 * s
        shadow.shadowOffset = NSSize(width: 0, height: -8 * s)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.set()
    }
    orange.setFill()
    squircle.fill()
    NSShadow().set()

    let c = NSGraphicsContext.current!.cgContext
    c.saveGState()
    c.translateBy(x: body.minX, y: body.maxY)
    c.scaleBy(x: body.width / 100, y: -body.height / 100)
    CicadaLogo.drawIcon(c, unit: body.width / 100)
    c.restoreGState()

    if dev {
        NSGraphicsContext.saveGraphicsState()
        squircle.addClip()
        ink.setFill()
        let band = ios ? NSRect(x: 0, y: 0, width: 1024 * s, height: 190 * s) : NSRect(x: body.minX, y: body.minY, width: body.width, height: 170 * s)
        band.fill()
        let font = NSFont.systemFont(ofSize: 110 * s, weight: .heavy)
        let text = NSAttributedString(string: "DEV", attributes: [
            .font: font, .foregroundColor: NSColor.white, .kern: 14 * s,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: band.midX - size.width / 2 + 7 * s, y: band.minY + (band.height - size.height) / 2 + 6 * s))
        NSGraphicsContext.restoreGraphicsState()
    }
    NSGraphicsContext.restoreGraphicsState()
    if ios, let image = rep.cgImage,
       let opaque = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
        opaque.draw(image, in: CGRect(x: 0, y: 0, width: px, height: px))
        if let flat = opaque.makeImage() { return NSBitmapImageRep(cgImage: flat).representation(using: .png, properties: [:])! }
    }
    return rep.representation(using: .png, properties: [:])!
}

let args = Array(CommandLine.arguments.dropFirst())
let dev = args.contains("--dev")
if let i = args.firstIndex(of: "--ios"), i + 1 < args.count {
    try render(1024, dev: dev, ios: true).write(to: URL(fileURLWithPath: args[i + 1]))
    exit(0)
}
let out = URL(fileURLWithPath: args.first { $0 != "--dev" } ?? "AppIcon.iconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size, dev: dev).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2, dev: dev).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
