import MStatLayout
import SwiftUI

/// Applies the module theme above a panel view: panels read `\.theme` in their own body,
/// so it must be set by their parent, not inside them.
struct ThemedPanel: View {
    @EnvironmentObject private var store: LayoutStore
    let kind: MetricKind

    var body: some View {
        Group {
            switch kind {
            case .cpu: CPUPanel()
            case .memory: MemoryPanel()
            case .disk: DiskPanel()
            case .network: NetworkPanel()
            case .sensors: SensorsPanel()
            }
        }
        .environment(\.theme, store.theme(for: kind))
    }
}

/// Panel whose cards follow the user layout: only visible sections, in the chosen order.
struct SectionedPanel<Section: View>: View {
    @EnvironmentObject private var store: LayoutStore
    let kind: MetricKind
    @ViewBuilder let section: (SectionID) -> Section

    var body: some View {
        let ids = store.module(kind).visibleSections
        PanelContainer(kind: kind) {
            if ids.isEmpty {
                Card {
                    Text("Toutes les sections sont masquées. Réglages › \(kind.title) pour en afficher.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(ids, id: \.self) { id in
                section(id)
            }
        }
        .environment(\.theme, store.theme(for: kind))
    }
}
