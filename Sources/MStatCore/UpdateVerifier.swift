import CryptoKit
import Foundation

/// What a release publishes as `latest.json` next to its zip.
public struct UpdateManifest: Codable, Equatable, Sendable {
    public var version: String
    public var notes: String
    public var url: URL
    /// Hex SHA-256 of the zip.
    public var sha256: String
    /// Base64 Ed25519 signature of the zip bytes.
    public var signature: String
    public var minimumSystemVersion: String?

    public init(version: String, notes: String, url: URL, sha256: String, signature: String,
                minimumSystemVersion: String? = nil) {
        self.version = version
        self.notes = notes
        self.url = url
        self.sha256 = sha256
        self.signature = signature
        self.minimumSystemVersion = minimumSystemVersion
    }
}

public enum UpdateError: Error, Equatable, LocalizedError {
    case badManifest
    case checksumMismatch
    case badSignature
    case unsupportedSystem(String)

    public var errorDescription: String? {
        switch self {
        case .badManifest: "Description de mise à jour invalide."
        case .checksumMismatch: "Le fichier téléchargé est corrompu (somme de contrôle)."
        case .badSignature: "Signature invalide : mise à jour refusée."
        case let .unsupportedSystem(v): "Cette version demande macOS \(v) ou plus récent."
        }
    }
}

public enum UpdateVerifier {
    /// Ed25519 public key of the release signing key (raw 32 bytes, base64).
    /// The private key never leaves the maintainer's Mac (~/.mstat-release/updater.key).
    public static let releasePublicKey = "ecMl6YLSKX31Qbu8jc2+y4U+qOQdUMo2gjj/9y2eMmo="

    /// Semantic version comparison: "1.2.10" > "1.2.9", missing parts count as 0, a leading "v" is ignored.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            let trimmed = v.hasPrefix("v") ? String(v.dropFirst()) : v
            return trimmed.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    public static func decodeManifest(_ data: Data) throws -> UpdateManifest {
        guard let m = try? JSONDecoder().decode(UpdateManifest.self, from: data),
              !m.version.isEmpty, m.url.scheme == "https" || m.url.isFileURL || m.url.host == "localhost" ||
                m.url.host == "127.0.0.1"
        else { throw UpdateError.badManifest }
        return m
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Accepts the archive only if both its checksum and its signature match the manifest.
    public static func verify(_ archive: Data, manifest: UpdateManifest,
                              publicKey: String = releasePublicKey) throws {
        guard sha256Hex(archive) == manifest.sha256.lowercased() else { throw UpdateError.checksumMismatch }
        guard let keyData = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let signature = Data(base64Encoded: manifest.signature),
              key.isValidSignature(signature, for: archive)
        else { throw UpdateError.badSignature }
    }

    public static func checkSystem(_ manifest: UpdateManifest,
                                   current: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) throws {
        guard let min = manifest.minimumSystemVersion else { return }
        let have = "\(current.majorVersion).\(current.minorVersion).\(current.patchVersion)"
        if isNewer(min, than: have) { throw UpdateError.unsupportedSystem(min) }
    }
}
