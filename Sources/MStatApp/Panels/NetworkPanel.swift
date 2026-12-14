import MStatLayout
import MStatCore
import SwiftUI

struct NetworkPanel: View {
    @EnvironmentObject var sampler: Sampler
    @Environment(\.theme) private var theme
    @ObservedObject private var publicIP = PublicIP.shared
    @ObservedObject private var location = LocationAccess.shared

    var body: some View {
        SectionedPanel(kind: .network) { id in
            switch id {
            case .netRates: netRatesSection
            case .netInterface: netInterfaceSection
            case .netAddresses: netAddressesSection
            case .netPublicIP: netPublicIPSection
            case .netTotals: netTotalsSection
            default: EmptyView()
            }
        }
        .onAppear {
            location.onGranted = { [weak sampler] in sampler?.refreshNetworkDetails() }
            sampler.refreshNetworkDetails()   // details refresh only every 30 s otherwise
        }
    }

    @ViewBuilder private var netRatesSection: some View {
        let n = sampler.network
        Card {
            HStack {
                BigRate(bytesPerSec: n.uploadBytesPerSec, label: "Envoi", color: theme.write)
                Spacer()
                BigRate(bytesPerSec: n.downloadBytesPerSec, label: "Réception", color: theme.read)
            }
            .padding(.horizontal, 16)
            MirroredBars(up: sampler.uploadHistory.values, down: sampler.downloadHistory.values,
                         upColor: theme.write, downColor: theme.read)
            HStack {
                Text("Pic envoi \(Fmt.rate(sampler.uploadHistory.values.max() ?? 0))")
                Spacer()
                Text("Pic réception \(Fmt.rate(sampler.downloadHistory.values.max() ?? 0))")
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var netInterfaceSection: some View {
        let n = sampler.network
        interfaceCard(n.interface)
    }

    @ViewBuilder private var netAddressesSection: some View {
        let n = sampler.network
        Card("Adresses IP") {
            LegendRow(color: nil, label: "IPv4", value: n.ipv4 ?? "–")
            if let v6 = n.ipv6 {
                LegendRow(color: nil, label: "IPv6", value: v6)
                    .truncationMode(.middle)
            }
            LegendRow(color: nil, label: "Routeur", value: n.router ?? "–")
        }
    }

    @ViewBuilder private var netPublicIPSection: some View {
        let n = sampler.network
        Card("IP publique") {
            publicIPRow
        }
    }

    @ViewBuilder private var netTotalsSection: some View {
        let n = sampler.network
        Card("Depuis le démarrage") {
            LegendRow(color: theme.read, label: "Reçu", value: Fmt.diskBytes(n.totalReceived))
            LegendRow(color: theme.write, label: "Envoyé", value: Fmt.diskBytes(n.totalSent))
        }
    
    }

    @ViewBuilder
    private func interfaceCard(_ i: NetworkInterfaceInfo?) -> some View {
        Card(trailing: i?.name) {
            if let i {
                HStack(spacing: 8) {
                    Image(systemName: i.kind == .wifi ? "wifi" : "cable.connector.horizontal")
                        .foregroundStyle(theme.accent)
                    Text(i.kind == .wifi ? (i.ssid ?? "Wi-Fi") : i.kind.rawValue)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    if i.kind == .wifi, i.ssid == nil {
                        Button("Afficher le nom") { location.request() }
                            .buttonStyle(.borderless)
                            .font(.system(size: 11.5))
                            .help("macOS demande l'autorisation de localisation pour révéler le nom du réseau Wi-Fi.")
                    }
                }
                if let rssi = i.rssi {
                    LegendRow(color: nil, label: "Signal",
                              value: "\(NetworkMath.signalQuality(rssi: rssi)) · \(rssi) dBm")
                }
                if let rssi = i.rssi, let noise = i.noise {
                    LegendRow(color: nil, label: "Rapport signal/bruit", value: "\(rssi - noise) dB")
                }
                if let rate = i.linkRate {
                    LegendRow(color: nil, label: "Débit de liaison", value: String(format: "%.0f Mb/s", rate))
                }
            } else {
                Label("Pas de connexion", systemImage: "wifi.slash")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var publicIPRow: some View {
        switch publicIP.state {
        case .idle:
            HStack {
                Text("Non récupérée").font(.system(size: 12.5)).foregroundStyle(.secondary)
                Spacer()
                Button("Afficher l'IP publique") { publicIP.fetch() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11.5))
                    .help("Interroge api.ipify.org, qui voit ton adresse IP.")
            }
        case .loading:
            HStack {
                ProgressView().controlSize(.small)
                Text("Recherche…").font(.system(size: 12.5)).foregroundStyle(.secondary)
            }
        case let .value(ip, date):
            HStack {
                Text(ip).font(.system(size: 13, weight: .medium).monospacedDigit()).textSelection(.enabled)
                Spacer()
                Text(date, style: .relative).font(.system(size: 11)).foregroundStyle(.secondary)
                Button { publicIP.fetch(force: true) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Rafraîchir")
            }
        case let .failed(message):
            HStack {
                Text(message).font(.system(size: 11.5)).foregroundStyle(theme.system).lineLimit(2)
                Spacer()
                Button("Réessayer") { publicIP.fetch(force: true) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11.5))
            }
        }
    }
}
