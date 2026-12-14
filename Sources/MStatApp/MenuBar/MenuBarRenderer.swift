import AppKit

/// Draws menu bar items as template images (macOS tints them for light/dark menu bars).
enum MenuBarRenderer {
    static let height: CGFloat = 22

    static func image(_ style: MenuBarStyle, _ c: MenuBarContent) -> NSImage {
        switch style {
        case .text: text(c)
        case .bar: bar(c)
        case .graph: graph(c)
        case .rates: rates(up: c.caption, down: c.value)
        }
    }

    /// Renders once into a 2x bitmap. A drawing-handler image would be re-drawn for every
    /// menu bar replicant (one per display) on each update.
    private static func make(width: CGFloat, _ draw: @escaping (NSRect) -> Void) -> NSImage {
        let size = NSSize(width: width, height: height)
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(width * scale)),
                                         pixelsHigh: Int(height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else {
            return NSImage(size: size)
        }
        // Point size must be set before creating the context, which takes its scale from it.
        rep.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return NSImage(size: size) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw(NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }

    private static func attrs(_ font: NSFont, align: NSTextAlignment = .center) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        return [.font: font, .paragraphStyle: style, .foregroundColor: NSColor.black]
    }

    private static let captionFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)

    private static func width(of s: String, _ font: NSFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Two lines: small caption above, value below.
    static func text(_ c: MenuBarContent) -> NSImage {
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let w = max(width(of: c.caption, captionFont), width(of: c.value, valueFont)) + 4
        return make(width: w) { _ in
            (c.caption as NSString).draw(in: NSRect(x: 0, y: 11.5, width: w, height: 10), withAttributes: attrs(captionFont))
            (c.value as NSString).draw(in: NSRect(x: 0, y: -0.5, width: w, height: 13), withAttributes: attrs(valueFont))
        }
    }

    /// Caption above a horizontal capsule filled to `fraction`.
    static func bar(_ c: MenuBarContent) -> NSImage {
        let w: CGFloat = 30
        return make(width: w) { _ in
            (c.caption as NSString).draw(in: NSRect(x: 0, y: 11.5, width: w, height: 10), withAttributes: attrs(captionFont))
            let outer = NSRect(x: 2.5, y: 2.5, width: w - 5, height: 8)
            let border = NSBezierPath(roundedRect: outer, xRadius: 4, yRadius: 4)
            border.lineWidth = 1.2
            NSColor.black.setStroke()
            border.stroke()
            let f = min(1, max(0, c.fraction.isFinite ? c.fraction : 0))
            let inner = NSRect(x: outer.minX + 1.8, y: outer.minY + 1.8,
                               width: max(2.5, (outer.width - 3.6) * f), height: outer.height - 3.6)
            NSColor.black.setFill()
            NSBezierPath(roundedRect: inner, xRadius: 2.2, yRadius: 2.2).fill()
        }
    }

    /// Two right-aligned lines with arrows. Fixed width so the item does not jitter as rates change.
    static func rates(up: String, down: String) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .medium)
        let w = width(of: "↑ 1000 Ko/s", font) + 2
        return make(width: w) { _ in
            let a = attrs(font, align: .right)
            ("↑ " + up as NSString).draw(in: NSRect(x: 0, y: 10.5, width: w, height: 11.5), withAttributes: a)
            ("↓ " + down as NSString).draw(in: NSRect(x: 0, y: 0, width: w, height: 11.5), withAttributes: a)
        }
    }

    /// Vertical caption letters, then a framed bar graph of recent history.
    static func graph(_ c: MenuBarContent) -> NSImage {
        let letterFont = NSFont.systemFont(ofSize: 7, weight: .bold)
        let letters = Array(c.caption.prefix(3))
        let boxW: CGFloat = 30
        let w: CGFloat = 9 + boxW + 1
        return make(width: w) { _ in
            let lineH: CGFloat = 7
            let startY = (height + CGFloat(letters.count) * lineH) / 2 - lineH - 0.5
            for (i, ch) in letters.enumerated() {
                (String(ch) as NSString).draw(in: NSRect(x: 0, y: startY - CGFloat(i) * lineH, width: 8, height: 9),
                                              withAttributes: attrs(letterFont))
            }
            let box = NSRect(x: 9.5, y: 2.5, width: boxW, height: height - 5)
            let border = NSBezierPath(roundedRect: box, xRadius: 2.5, yRadius: 2.5)
            border.lineWidth = 1.2
            NSColor.black.setStroke()
            border.stroke()
            let inner = box.insetBy(dx: 1.8, dy: 1.8)
            let barW: CGFloat = 1.5
            let count = Int(inner.width / barW)
            NSColor.black.setFill()
            for (i, v) in c.history.suffix(count).reversed().enumerated() {
                let h = inner.height * CGFloat(min(1, max(0, v.isFinite ? v : 0)))
                guard h >= 0.5 else { continue }
                NSRect(x: inner.maxX - CGFloat(i + 1) * barW, y: inner.minY, width: barW, height: h).fill()
            }
        }
    }
}
