import AppKit
import CoreGraphics

/// The four selectable app icons. Each is drawn in code on a 200 × 200 design grid,
/// so it stays sharp at every size and needs no image files.
///
/// This file uses only AppKit and Core Graphics so `scripts/render_icons.sh` can compile
/// it on its own to produce `packaging/AppIcon.icns`.
public enum AppIconStyle: String, CaseIterable, Identifiable, Sendable {
    case graphite
    case document
    case timeline
    case layers

    /// The icon in the app bundle (packaging/AppIcon.icns).
    public static let bundled: AppIconStyle = .graphite

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .graphite: "石墨匯出"
        case .document: "對話成文件"
        case .timeline: "時間軸選取"
        case .layers: "黑白疊層"
        }
    }

    public var summary: String {
        switch self {
        case .graphite: "深灰底、對話框與藍色下載箭頭"
        case .document: "藍底白色文件與對話標記"
        case .timeline: "淺灰底訊息時間軸，橘點標出選取範圍"
        case .layers: "近黑底兩層對話框與青綠色箭頭"
        }
    }

    /// The icon as an image that redraws at whatever resolution it is shown.
    public func image(size: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            AppIconArtwork.draw(self, in: context, size: rect.width)
            return true
        }
    }

    /// A fixed-resolution bitmap (for writing files).
    public func bitmap(pixels: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        AppIconArtwork.draw(self, in: context, size: CGFloat(pixels))
        return context.makeImage()
    }
}

enum AppIconArtwork {
    /// Draws `style` filling a `size` × `size` square whose origin is at the bottom left
    /// (Core Graphics' default). Follows the macOS icon grid: the rounded square takes
    /// 824/1024 of the canvas, leaving room for the shadow.
    static func draw(_ style: AppIconStyle, in context: CGContext, size: CGFloat) {
        context.saveGState()
        defer { context.restoreGState() }

        // Switch to the design grid: y grows downward like the SVG mock-ups, the
        // 180-unit rounded square (x, y = 10…190) maps onto the icon body.
        let body = size * 824 / 1024
        let scale = body / 180
        context.translateBy(x: 0, y: size)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: (size - body) / 2 - 10 * scale, y: (size - body) / 2 - 10 * scale)
        context.scaleBy(x: scale, y: scale)

        let plate = CGPath(roundedRect: CGRect(x: 10, y: 10, width: 180, height: 180),
                           cornerWidth: 40, cornerHeight: 40, transform: nil)
        // Soft drop shadow under the plate, as on system icons. In the flipped grid a
        // positive y offset in user space points up, so the offset is negated.
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -2.2 * scale), blur: 5 * scale,
                          color: CGColor(gray: 0, alpha: 0.28))
        context.addPath(plate)
        context.setFillColor(background(of: style))
        context.fillPath()
        context.restoreGState()

        context.addPath(plate)
        context.clip()
        switch style {
        case .graphite: drawGraphite(context)
        case .document: drawDocument(context)
        case .timeline: drawTimeline(context, plate: plate)
        case .layers: drawLayers(context)
        }
    }

    private static func background(of style: AppIconStyle) -> CGColor {
        switch style {
        case .graphite: color(0x2B3038)
        case .document: color(0x2563EB)
        case .timeline: color(0xF2F3F5)
        case .layers: color(0x121417)
        }
    }

    // MARK: - Designs

    /// A: white outlined speech bubble with a blue download arrow.
    private static func drawGraphite(_ context: CGContext) {
        let bubble = bubblePath(left: 44, top: 54, right: 156, bottom: 132, radius: 16,
                                tail: [CGPoint(x: 96, y: 132), CGPoint(x: 72, y: 150), CGPoint(x: 72, y: 132)])
        stroke(context, bubble, color: color(0xFFFFFF), width: 8)

        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: 100, y: 72))
        arrow.addLine(to: CGPoint(x: 100, y: 110))
        arrow.move(to: CGPoint(x: 84, y: 96))
        arrow.addLine(to: CGPoint(x: 100, y: 112))
        arrow.addLine(to: CGPoint(x: 116, y: 96))
        stroke(context, arrow, color: color(0x5AA9FF), width: 9)
    }

    /// B: white document with a folded corner and a small chat badge.
    private static func drawDocument(_ context: CGContext) {
        let page = CGMutablePath()
        page.move(to: CGPoint(x: 74, y: 42))
        page.addLine(to: CGPoint(x: 118, y: 42))
        page.addLine(to: CGPoint(x: 146, y: 70))
        page.addArc(tangent1End: CGPoint(x: 146, y: 158), tangent2End: CGPoint(x: 66, y: 158), radius: 8)
        page.addArc(tangent1End: CGPoint(x: 66, y: 158), tangent2End: CGPoint(x: 66, y: 42), radius: 8)
        page.addArc(tangent1End: CGPoint(x: 66, y: 42), tangent2End: CGPoint(x: 118, y: 42), radius: 8)
        page.closeSubpath()
        fill(context, page, color: color(0xFFFFFF))

        let fold = CGMutablePath()
        fold.move(to: CGPoint(x: 118, y: 42))
        fold.addLine(to: CGPoint(x: 118, y: 64))
        fold.addArc(tangent1End: CGPoint(x: 118, y: 70), tangent2End: CGPoint(x: 146, y: 70), radius: 6)
        fold.addLine(to: CGPoint(x: 146, y: 70))
        fold.closeSubpath()
        fill(context, fold, color: color(0xBFD3FB))

        for (y, length, hex) in [(86.0, 46.0, 0x2563EB), (104.0, 46.0, 0x93B4F5), (122.0, 30.0, 0x93B4F5)] {
            let line = CGMutablePath()
            line.move(to: CGPoint(x: 84, y: y))
            line.addLine(to: CGPoint(x: 84 + length, y: y))
            stroke(context, line, color: color(hex), width: 8)
        }

        let badge = CGPath(ellipseIn: CGRect(x: 38, y: 114, width: 52, height: 52), transform: nil)
        fill(context, badge, color: color(0x1E3A8A))
        stroke(context, badge, color: color(0x2563EB), width: 6)
        for x in [52.0, 64.0, 76.0] {
            fill(context, CGPath(ellipseIn: CGRect(x: x - 4, y: 136, width: 8, height: 8), transform: nil), color: color(0xFFFFFF))
        }
    }

    /// C: light message timeline; two orange nodes mark the selected rows.
    private static func drawTimeline(_ context: CGContext, plate: CGPath) {
        let spine = CGMutablePath()
        spine.move(to: CGPoint(x: 62, y: 46))
        spine.addLine(to: CGPoint(x: 62, y: 154))
        stroke(context, spine, color: color(0xC9CCD3), width: 4)

        let rows: [(y: CGFloat, width: CGFloat, node: Int, bar: Int)] = [
            (62, 72, 0xF28C28, 0x2A2E35),
            (100, 56, 0xF28C28, 0x2A2E35),
            (138, 64, 0xC9CCD3, 0xC9CCD3),
        ]
        for row in rows {
            let node = CGPath(ellipseIn: CGRect(x: 53, y: row.y - 9, width: 18, height: 18), transform: nil)
            fill(context, node, color: color(row.node))
            stroke(context, node, color: color(0xF2F3F5), width: 3)
            let bar = CGPath(roundedRect: CGRect(x: 84, y: row.y - 8, width: row.width, height: 16),
                             cornerWidth: 8, cornerHeight: 8, transform: nil)
            fill(context, bar, color: color(row.bar))
        }
        // Hairline edge so the light plate stands out on light backgrounds.
        stroke(context, plate, color: color(0xD9DBE0), width: 3)
    }

    /// D: two stacked speech bubbles with a teal download arrow.
    private static func drawLayers(_ context: CGContext) {
        let back = CGPath(roundedRect: CGRect(x: 42, y: 46, width: 90, height: 62),
                          cornerWidth: 16, cornerHeight: 16, transform: nil)
        stroke(context, back, color: color(0xFFFFFF, alpha: 0.35), width: 7)

        let front = bubblePath(left: 68, top: 78, right: 158, bottom: 142, radius: 16,
                               tail: [CGPoint(x: 138, y: 142), CGPoint(x: 138, y: 158), CGPoint(x: 118, y: 142)])
        // A ring in the background colour separates the front bubble from the back one.
        stroke(context, front, color: color(0x121417), width: 10)
        fill(context, front, color: color(0xFFFFFF))

        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: 113, y: 92))
        arrow.addLine(to: CGPoint(x: 113, y: 124))
        arrow.move(to: CGPoint(x: 101, y: 113))
        arrow.addLine(to: CGPoint(x: 113, y: 125))
        arrow.addLine(to: CGPoint(x: 125, y: 113))
        stroke(context, arrow, color: color(0x14B8A6), width: 8)
    }

    // MARK: - Helpers

    /// Rounded rectangle whose bottom edge carries a tail. `tail` lists the points of the
    /// tail in drawing order (right to left along the bottom edge).
    private static func bubblePath(left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat,
                                   radius: CGFloat, tail: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left + radius, y: top))
        path.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right, y: bottom), radius: radius)
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: left, y: bottom), radius: radius)
        for point in tail { path.addLine(to: point) }
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left, y: top), radius: radius)
        path.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: right, y: top), radius: radius)
        path.closeSubpath()
        return path
    }

    private static func stroke(_ context: CGContext, _ path: CGPath, color: CGColor, width: CGFloat) {
        context.addPath(path)
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }

    private static func fill(_ context: CGContext, _ path: CGPath, color: CGColor) {
        context.addPath(path)
        context.setFillColor(color)
        context.fillPath()
    }

    private static func color(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha)
    }
}
