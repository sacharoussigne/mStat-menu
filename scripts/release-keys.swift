// Ed25519 keys for signing mStat updates.
//   swift scripts/release-keys.swift keygen <private key file>   creates the key pair, prints the public key
//   swift scripts/release-keys.swift pubkey <private key file>   prints the public key
//   swift scripts/release-keys.swift sign <private key file> <file>   prints the base64 signature of <file>
// The private key file holds the raw 32-byte key in base64. Keep it out of the repository.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func loadKey(_ path: String) -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8),
          let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { fail("cannot read key \(path)") }
    return key
}

let args = CommandLine.arguments.dropFirst()
switch (args.first, args.count) {
case ("keygen", 2):
    let path = args[args.startIndex + 1]
    guard !FileManager.default.fileExists(atPath: path) else { fail("\(path) already exists") }
    let key = Curve25519.Signing.PrivateKey()
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o700])
    FileManager.default.createFile(atPath: path, contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                                   attributes: [.posixPermissions: 0o600])
    print(key.publicKey.rawRepresentation.base64EncodedString())
case ("pubkey", 2):
    print(loadKey(args[args.startIndex + 1]).publicKey.rawRepresentation.base64EncodedString())
case ("sign", 3):
    let key = loadKey(args[args.startIndex + 1])
    guard let data = FileManager.default.contents(atPath: args[args.startIndex + 2]) else { fail("cannot read file") }
    print(try key.signature(for: data).base64EncodedString())
default:
    fail("usage: release-keys.swift keygen|pubkey <key> | sign <key> <file>")
}
