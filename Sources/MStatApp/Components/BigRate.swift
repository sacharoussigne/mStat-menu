import SwiftUI

/// Big rate number with a smaller unit and a colored legend below ("8,8 Mo/s ● Lecture").
struct BigRate: View {
    var bytesPerSec: Double
    var label: String
    var color: Color

    var body: some View {
        let (value, unit) = Fmt.rateParts(bytesPerSec)
        VStack(spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                Text(unit).font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            LegendRow(color: color, label: label, value: "").fixedSize()
        }
    }
}
