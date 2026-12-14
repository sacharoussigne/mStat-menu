import SwiftUI

/// Vertical bars, newest on the right. Several series are stacked on top of each other.
struct StackedBars: View {
    @Environment(\.theme) private var theme
    var series: [(values: [Double], color: Color)]
    var maxValue: Double? = nil
    var capacity = 60
    var height: CGFloat = 60

    var body: some View {
        Canvas { ctx, size in
            let barW = size.width / CGFloat(capacity)
            let gap: CGFloat = barW > 2.5 ? 1 : 0
            let count = series.map(\.values.count).max() ?? 0
            let totals = (0..<count).map { i in series.reduce(0.0) { $0 + value($1.values, i, count) } }
            let top = maxValue ?? max(totals.max() ?? 0, 1e-9) * 1.1
            for i in 0..<min(count, capacity) {
                let idx = count - 1 - i
                let x = size.width - CGFloat(i + 1) * barW
                var y = size.height
                for s in series {
                    let h = size.height * CGFloat(min(1, max(0, value(s.values, idx, count) / top)))
                    guard h > 0 else { continue }
                    y -= h
                    ctx.fill(Path(CGRect(x: x, y: y, width: barW - gap, height: h)), with: .color(s.color))
                }
            }
            var base = Path()
            base.move(to: CGPoint(x: 0, y: size.height - 0.5))
            base.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            ctx.stroke(base, with: .color(theme.track), lineWidth: 1)
        }
        .frame(height: height)
    }

    /// Series may differ in length: align them on their newest sample.
    private func value(_ v: [Double], _ i: Int, _ count: Int) -> Double {
        let j = i - (count - v.count)
        return j >= 0 && j < v.count && v[j].isFinite ? v[j] : 0
    }
}

/// Bars going up for one series and down for the other (read/write, as in iStat).
struct MirroredBars: View {
    @Environment(\.theme) private var theme
    var up: [Double]
    var down: [Double]
    var upColor: Color
    var downColor: Color
    var capacity = 60
    var height: CGFloat = 70

    var body: some View {
        Canvas { ctx, size in
            let mid = size.height / 2
            let barW = size.width / CGFloat(capacity)
            let gap: CGFloat = barW > 2.5 ? 1 : 0
            let top = max((up + down).filter(\.isFinite).max() ?? 0, 1)
            func draw(_ values: [Double], _ color: Color, upward: Bool) {
                for (i, v) in values.suffix(capacity).reversed().enumerated() where v.isFinite && v > 0 {
                    let h = max(1, mid * CGFloat(min(1, v / top)))
                    let x = size.width - CGFloat(i + 1) * barW
                    let rect = upward ? CGRect(x: x, y: mid - h, width: barW - gap, height: h)
                                      : CGRect(x: x, y: mid, width: barW - gap, height: h)
                    ctx.fill(Path(rect), with: .color(color))
                }
            }
            draw(up, upColor, upward: true)
            draw(down, downColor, upward: false)
            var axis = Path()
            axis.move(to: CGPoint(x: 0, y: mid))
            axis.addLine(to: CGPoint(x: size.width, y: mid))
            ctx.stroke(axis, with: .color(theme.track), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
        }
        .frame(height: height)
    }
}
