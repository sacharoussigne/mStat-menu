import SwiftUI

struct RingSegment {
    var fraction: Double
    var color: Color
}

/// Circular gauge with stacked colored segments and a centered value.
struct RingGauge: View {
    @Environment(\.theme) private var theme
    var segments: [RingSegment]
    var value: String = ""
    var unit: String = ""
    var caption: String?
    var size: CGFloat = 64
    var lineWidth: CGFloat?

    init(segments: [RingSegment], value: String = "", unit: String = "", caption: String? = nil,
         size: CGFloat = 64, lineWidth: CGFloat? = nil) {
        self.segments = segments
        self.value = value
        self.unit = unit
        self.caption = caption
        self.size = size
        self.lineWidth = lineWidth
    }

    init(fraction: Double, color: Color, value: String = "", unit: String = "", caption: String? = nil,
         size: CGFloat = 64, lineWidth: CGFloat? = nil) {
        self.init(segments: [RingSegment(fraction: fraction, color: color)], value: value, unit: unit,
                  caption: caption, size: size, lineWidth: lineWidth)
    }

    private var stroke: CGFloat { lineWidth ?? max(2.5, size * 0.085) }

    private var starts: [Double] {
        var acc = 0.0
        return segments.map { s in defer { acc += clamp(s.fraction) }; return acc }
    }

    var body: some View {
        ZStack {
            Circle().stroke(theme.track, lineWidth: stroke)
            ForEach(Array(segments.enumerated()), id: \.offset) { i, seg in
                let start = min(1, starts[i])
                Circle()
                    .trim(from: start, to: min(1, start + clamp(seg.fraction)))
                    .stroke(seg.color, style: StrokeStyle(lineWidth: stroke, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            if !value.isEmpty || caption != nil {
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(value)
                            .font(.system(size: size * 0.27, weight: .semibold, design: .rounded).monospacedDigit())
                        if !unit.isEmpty {
                            Text(unit).font(.system(size: size * 0.14, weight: .semibold, design: .rounded))
                        }
                    }
                    if let caption {
                        Text(caption.uppercased())
                            .font(.system(size: max(7.5, size * 0.11), weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                // Keep text clear of the ring: 4-digit values must not touch the stroke.
                .padding(stroke + size * 0.1)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.35), value: segments.map(\.fraction))
    }

    private func clamp(_ v: Double) -> Double { v.isFinite ? min(1, max(0, v)) : 0 }
}
