import CryptoKit
import Foundation
import Testing
@testable import MStatCore

@Suite struct UpdateTests {
    @Test func versionComparison() {
        #expect(UpdateVerifier.isNewer("1.2.10", than: "1.2.9"))
        #expect(UpdateVerifier.isNewer("v2.0", than: "1.9.9"))
        #expect(UpdateVerifier.isNewer("1.0.1", than: "1.0"))
        #expect(!UpdateVerifier.isNewer("1.0.0", than: "1.0"))
        #expect(!UpdateVerifier.isNewer("0.9.9", than: "1.0.0"))
    }

    private func signed(_ data: Data, key: Curve25519.Signing.PrivateKey) throws -> UpdateManifest {
        UpdateManifest(version: "1.0.1", notes: "Fixes", url: URL(string: "https://example.com/a.zip")!,
                       sha256: UpdateVerifier.sha256Hex(data),
                       signature: try key.signature(for: data).base64EncodedString())
    }

    @Test func validSignatureAccepted() throws {
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        let zip = Data("archive".utf8)
        try UpdateVerifier.verify(zip, manifest: try signed(zip, key: key), publicKey: pub)
    }

    @Test func tamperedArchiveRefused() throws {
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        var m = try signed(Data("archive".utf8), key: key)
        #expect(throws: UpdateError.checksumMismatch) {
            try UpdateVerifier.verify(Data("evil".utf8), manifest: m, publicKey: pub)
        }
        // Attacker also fixes the checksum: the signature still fails.
        m.sha256 = UpdateVerifier.sha256Hex(Data("evil".utf8))
        #expect(throws: UpdateError.badSignature) {
            try UpdateVerifier.verify(Data("evil".utf8), manifest: m, publicKey: pub)
        }
    }

    @Test func otherKeyRefused() throws {
        let zip = Data("archive".utf8)
        let m = try signed(zip, key: Curve25519.Signing.PrivateKey())
        let otherPub = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        #expect(throws: UpdateError.badSignature) { try UpdateVerifier.verify(zip, manifest: m, publicKey: otherPub) }
    }

    @Test func manifestDecoding() throws {
        let json = #"{"version":"1.0.1","notes":"x","url":"https://github.com/a/b.zip","sha256":"ab","signature":"cd","minimumSystemVersion":"14.0"}"#
        let m = try UpdateVerifier.decodeManifest(Data(json.utf8))
        #expect(m.version == "1.0.1")
        #expect(throws: UpdateError.badManifest) { try UpdateVerifier.decodeManifest(Data("{}".utf8)) }
        let http = json.replacingOccurrences(of: "https://github.com", with: "http://evil.com")
        #expect(throws: UpdateError.badManifest) { try UpdateVerifier.decodeManifest(Data(http.utf8)) }
    }

    @Test func minimumSystem() throws {
        var m = UpdateManifest(version: "1", notes: "", url: URL(string: "https://x/y")!, sha256: "", signature: "")
        m.minimumSystemVersion = "15.0"
        #expect(throws: UpdateError.unsupportedSystem("15.0")) {
            try UpdateVerifier.checkSystem(m, current: OperatingSystemVersion(majorVersion: 14, minorVersion: 6, patchVersion: 0))
        }
        try UpdateVerifier.checkSystem(m, current: OperatingSystemVersion(majorVersion: 26, minorVersion: 5, patchVersion: 0))
    }
}
