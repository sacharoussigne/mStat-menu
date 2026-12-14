import Foundation

/// Public IP lookup through api.ipify.org. Runs only when the user asks for it, result cached 10 min.
@MainActor
final class PublicIP: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case value(String, Date)
        case failed(String)
    }

    static let shared = PublicIP()
    @Published private(set) var state: State = .idle

    func fetch(force: Bool = false) {
        if case let .value(_, date) = state, !force, Date().timeIntervalSince(date) < 600 { return }
        if state == .loading { return }
        state = .loading
        Task {
            do {
                var request = URLRequest(url: URL(string: "https://api.ipify.org")!)
                request.timeoutInterval = 5
                let session = URLSession(configuration: .ephemeral)
                let (data, response) = try await session.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let ip = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !ip.isEmpty, ip.count <= 45 else {
                    state = .failed("Réponse invalide")
                    return
                }
                state = .value(ip, Date())
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}
