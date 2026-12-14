import AppKit
import MStatLayout

/// One element ready to draw: its width, a key describing what is visible, and the drawing itself.
struct ElementDrawing {
    var width: CGFloat
    var key: String
    var draw: (_ x: CGFloat) -> Void
}

/// Draws menu bar items as template images (macOS tints them for light/dark menu bars).
/// An item is a row of elements (label, icon, value, bar, graph…) chosen by the user.
enum MenuBarRenderer {
    static let height: CGFloat = 22

    // MARK: Composition

    static func drawings(_ elements: [MenuElement], _ ctx: RenderContext) -> [ElementDrawing] {
        elements.map { drawing($0, ctx) }
    }

    static func key(_ drawings: [ElementDrawing]) -> String {
        drawings.map(\.key).joined(separator: "‖")
    }

    /// Elements side by side, rendered once into a 2x bitmap.
    /// - Parameter template: monochrome image tinted by macOS; false when elements carry colors.
    static func image(_ drawings: [ElementDrawing], spacing: CGFloat, template: Bool = true) -> NSImage {
        guard !drawings.isEmpty else { return placeholder() }
        let total = drawings.map(\.width).reduce(0, +) + spacing * CGFloat(drawings.count - 1)
        return make(width: ceil(total), template: template) { _ in
            var x: CGFloat = 0
            for d in drawings {
                d.draw(x)
                x += d.width + spacing
            }
        }
    }

    /// Shown when the user removed every element: keeps the item clickable.
    private static func placeholder() -> NSImage {
        make(width: 14) { _ in
            NSColor.black.withAlphaComponent(0.5).setStroke()
            let p = NSBezierPath(ovalIn: NSRect(x: 2, y: 6, width: 10, height: 10))
            p.lineWidth = 1.2
            p.stroke()
        }
    }

    /// Renders once into a 2x bitmap. A drawing-handler image would be re-drawn for every
    /// menu bar replicant (one per display) on each update.
    private static func make(width: CGFloat, template: Bool = true, _ draw: @escaping (NSRect) -> Void) -> NSImage {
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
        image.isTemplate = template
        return image
    }

    // MARK: Text helpers

    private static func attrs(_ font: NSFont, align: NSTextAlignment = .center,
                              color: NSColor = .black) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        return [.font: font, .paragraphStyle: style, .foregroundColor: color]
    }

    private static let captionFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let singleFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    private static func width(of s: String, _ font: NSFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }

    private static func q(_ v: Double, _ steps: Double) -> Int { Int((v.isFinite ? min(max(v, 0), 1) : 0) * steps) }

    // MARK: Elements

    private static func drawing(_ e: MenuElement, _ ctx: RenderContext) -> ElementDrawing {
        let ink = ctx.ink
        let colored = ctx.elementColors[e.id]
        let fill = colored ?? ink
        var d: ElementDrawing = switch e.kind {
        case .label: label(e.caption ?? "", vertical: e.vertical ?? true, color: fill)
        case .icon: icon(ctx.kind.symbol, color: colored)
        case .value: value(ctx.reading(e.metric), top: e.secondary.map { ctx.reading($0).text } ?? e.caption,
                           topWidest: e.secondary.map { ctx.reading($0).widestText }, ink: ink, fill: fill)
        case .bar: bar(ctx.reading(e.metric).fraction, caption: e.caption, ink: ink, fill: fill)
        case .verticalBar: verticalBar(ctx.reading(e.metric).fraction, ink: ink, fill: fill)
        case .history: history(ctx.reading(e.metric).history, ink: ink, fill: fill)
        case .cores: cores(ctx.perCore, efficiencyCount: ctx.efficiencyCores, ink: ink,
                           colors: ctx.coresColors ?? (colored ?? ink, colored ?? ink))
        case .ring: ring(ctx.reading(e.metric).fraction, ink: ink, fill: fill)
        case .rates: rates(up: ctx.reading(.netUp).text, down: ctx.reading(.netDown).text, ink: ink, fill: fill)
        }
        // Colors and ink are part of what is visible: include them so a change triggers a redraw.
        d.key += "|" + Self.colorKey(ink) + "/" + Self.colorKey(colored)
        if e.kind == .cores, let c = ctx.coresColors { d.key += colorKey(c.efficiency) + colorKey(c.performance) }
        return d
    }

    private static func colorKey(_ c: NSColor?) -> String {
        guard let c = c?.usingColorSpace(.sRGB) else { return "-" }
        return Hex.string(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }

    static func label(_ text: String, vertical: Bool, color: NSColor = .black) -> ElementDrawing {
        if vertical {
            let letters = Array(text.prefix(4))
            let font = NSFont.systemFont(ofSize: 7, weight: .bold)
            return ElementDrawing(width: 8, key: "L|\(text)|v") { x in
                let lineH: CGFloat = 7
                let startY = (height + CGFloat(letters.count) * lineH) / 2 - lineH - 0.5
                for (i, ch) in letters.enumerated() {
                    (String(ch) as NSString).draw(in: NSRect(x: x, y: startY - CGFloat(i) * lineH, width: 8, height: 9),
                                                  withAttributes: attrs(font, color: color))
                }
            }
        }
        let font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        let w = width(of: text, font) + 2
        return ElementDrawing(width: w, key: "L|\(text)") { x in
            (text as NSString).draw(in: NSRect(x: x, y: 4, width: w, height: 13), withAttributes: attrs(font, color: color))
        }
    }

    static func icon(_ symbol: String, color: NSColor? = nil) -> ElementDrawing {
        var config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        if let color { config = config.applying(NSImage.SymbolConfiguration(paletteColors: [color])) }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        let size = image?.size ?? NSSize(width: 14, height: 14)
        return ElementDrawing(width: ceil(size.width) + 1, key: "I|\(symbol)") { x in
            image?.draw(in: NSRect(x: x + 0.5, y: (height - size.height) / 2, width: size.width, height: size.height))
        }
    }

    /// Main value; with `top`, a small caption (or secondary value) above it.
    static func value(_ r: MetricReading, top: String?, topWidest: String?,
                      ink: NSColor = .black, fill: NSColor = .black) -> ElementDrawing {
        guard let top, !top.isEmpty else {
            let w = max(width(of: r.widestText, singleFont), width(of: r.text, singleFont)) + 2
            return ElementDrawing(width: w, key: "V|\(r.text)") { x in
                (r.text as NSString).draw(in: NSRect(x: x, y: 2.5, width: w, height: 15),
                                          withAttributes: attrs(singleFont, color: fill))
            }
        }
        let w = max(width(of: top, captionFont), width(of: topWidest ?? top, captionFont),
                    width(of: r.text, valueFont), width(of: r.widestText, valueFont)) + 2
        return ElementDrawing(width: w, key: "V|\(top)|\(r.text)") { x in
            (top as NSString).draw(in: NSRect(x: x, y: 11.5, width: w, height: 10), withAttributes: attrs(captionFont, color: ink))
            (r.text as NSString).draw(in: NSRect(x: x, y: -0.5, width: w, height: 13),
                                      withAttributes: attrs(valueFont, color: fill))
        }
    }

    static func bar(_ fraction: Double, caption: String?, ink: NSColor = .black, fill: NSColor = .black) -> ElementDrawing {
        let w: CGFloat = 28
        let hasCaption = !(caption ?? "").isEmpty
        return ElementDrawing(width: w, key: "B|\(caption ?? "")|\(q(fraction, 50))") { x in
            if let caption, hasCaption {
                (caption as NSString).draw(in: NSRect(x: x, y: 11.5, width: w, height: 10),
                                           withAttributes: attrs(captionFont, color: ink))
            }
            let outer = NSRect(x: x + 1.5, y: hasCaption ? 2.5 : 7, width: w - 3, height: 8)
            let border = NSBezierPath(roundedRect: outer, xRadius: 4, yRadius: 4)
            border.lineWidth = 1.2
            ink.setStroke()
            border.stroke()
            let f = CGFloat(q(fraction, 50)) / 50
            let inner = NSRect(x: outer.minX + 1.8, y: outer.minY + 1.8,
                               width: max(2.5, (outer.width - 3.6) * f), height: outer.height - 3.6)
            fill.setFill()
            NSBezierPath(roundedRect: inner, xRadius: 2.2, yRadius: 2.2).fill()
        }
    }

    static func verticalBar(_ fraction: Double, ink: NSColor = .black, fill: NSColor = .black) -> ElementDrawing {
        ElementDrawing(width: 9, key: "VB|\(q(fraction, 34))") { x in
            let outer = NSRect(x: x + 0.6, y: 2.5, width: 7.8, height: 17)
            let border = NSBezierPath(roundedRect: outer, xRadius: 3, yRadius: 3)
            border.lineWidth = 1.2
            ink.setStroke()
            border.stroke()
            let f = CGFloat(q(fraction, 34)) / 34
            let inner = NSRect(x: outer.minX + 1.8, y: outer.minY + 1.8,
                               width: outer.width - 3.6, height: max(1.5, (outer.height - 3.6) * f))
            fill.setFill()
            NSBezierPath(roundedRect: inner, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }

    /// Framed bar graph of recent values (newest on the right).
    static func history(_ values: [Double], ink: NSColor = .black, fill: NSColor = .black) -> ElementDrawing {
        let boxW: CGFloat = 30
        let barW: CGFloat = 1.5
        let count = Int((boxW - 3.6) / barW)
        let shown = Array(values.suffix(count))
        let key = "H|" + shown.map { String(q($0, 16)) }.joined(separator: ",")
        return ElementDrawing(width: boxW + 1, key: key) { x in
            let box = NSRect(x: x + 0.5, y: 2.5, width: boxW, height: height - 5)
            framedBars(in: box, values: shown, barWidth: barW, gap: 0, ink: ink, colorAt: { _ in fill })
        }
    }

    /// One bar per core, efficiency cores first (as numbered by macOS).
    static func cores(_ perCore: [Double], efficiencyCount: Int = 0, ink: NSColor = .black,
                      colors: (NSColor, NSColor) = (.black, .black)) -> ElementDrawing {
        let barW: CGFloat = 2, gap: CGFloat = 0.6
        let boxW = CGFloat(max(perCore.count, 1)) * (barW + gap) - gap + 3.6
        let key = "C|" + perCore.map { String(q($0, 16)) }.joined(separator: ",")
        return ElementDrawing(width: boxW + 1, key: key) { x in
            let box = NSRect(x: x + 0.5, y: 2.5, width: boxW, height: height - 5)
            framedBars(in: box, values: perCore, barWidth: barW, gap: gap, leftAligned: true, ink: ink,
                       colorAt: { $0 < efficiencyCount ? colors.0 : colors.1 })
        }
    }

    private static func framedBars(in box: NSRect, values: [Double], barWidth: CGFloat, gap: CGFloat,
                                   leftAligned: Bool = false, ink: NSColor, colorAt: (Int) -> NSColor) {
        let border = NSBezierPath(roundedRect: box, xRadius: 2.5, yRadius: 2.5)
        border.lineWidth = 1.2
        ink.setStroke()
        border.stroke()
        let inner = box.insetBy(dx: 1.8, dy: 1.8)
        for (i, v) in values.enumerated() {
            colorAt(i).setFill()
            let h = inner.height * CGFloat(q(v, 16)) / 16
            guard h >= 0.5 else { continue }
            let x = leftAligned
                ? inner.minX + CGFloat(i) * (barWidth + gap)
                : inner.maxX - CGFloat(values.count - i) * (barWidth + gap) + gap
            NSRect(x: x, y: inner.minY, width: barWidth, height: h).fill()
        }
    }

    static func ring(_ fraction: Double, ink: NSColor = .black, fill: NSColor = .black) -> ElementDrawing {
        ElementDrawing(width: 18, key: "R|\(q(fraction, 40))") { x in
            let center = NSPoint(x: x + 9, y: height / 2)
            let radius: CGFloat = 7
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 2.6
            ink.withAlphaComponent(0.3).setStroke()
            track.stroke()
            let f = CGFloat(q(fraction, 40)) / 40
            guard f > 0 else { return }
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * f, clockwise: true)
            arc.lineWidth = 2.6
            fill.setStroke()
            arc.stroke()
        }
    }

    /// Two right-aligned lines with arrows. Fixed width so the item does not jitter as rates change.
    static func rates(up: String, down: String, ink: NSColor = .black, fill: NSColor = .black) -> ElementDrawing {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .medium)
        let w = width(of: "↑ 1000 Ko/s", font) + 2
        return ElementDrawing(width: w, key: "RT|\(up)|\(down)") { x in
            ("↑ " + up as NSString).draw(in: NSRect(x: x, y: 10.5, width: w, height: 11.5),
                                         withAttributes: attrs(font, align: .right, color: ink))
            ("↓ " + down as NSString).draw(in: NSRect(x: x, y: 0, width: w, height: 11.5),
                                           withAttributes: attrs(font, align: .right, color: fill))
        }
    }
}
