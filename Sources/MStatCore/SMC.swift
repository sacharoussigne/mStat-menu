import Foundation
import IOKit

/// Four-character SMC key encoded as big-endian UInt32 (e.g. "F0Ac").
public func fourCC(_ s: String) -> UInt32 {
    s.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
}

public func fourCCString(_ v: UInt32) -> String {
    let bytes = [24, 16, 8, 0].map { UInt8((v >> UInt32($0)) & 0xFF) }
    return String(bytes: bytes, encoding: .ascii) ?? "????"
}

// Memory layout mirrors the C struct used by the AppleSMC user client (80 bytes).
struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

struct SMCKeyInfo {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
    // Explicit padding: Swift packs the next field after `size`, C after `stride`.
    var pad0: UInt8 = 0
    var pad1: UInt8 = 0
    var pad2: UInt8 = 0
}

typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

struct SMCParamStruct {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfo()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                           0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

enum SMCSelector: UInt8 {
    case readKey = 5
    case writeKey = 6
    case getKeyFromIndex = 8
    case getKeyInfo = 9
}

public struct SMCValue {
    public let key: String
    public let type: String
    public let bytes: [UInt8]

    /// Numeric interpretation of the raw bytes according to the SMC data type.
    public var doubleValue: Double? { SMCDecoder.decode(type: type, bytes: bytes) }
}

public enum SMCEncoder {
    /// Apple Silicon SMC floats are little-endian.
    public static func float(_ value: Double) -> [UInt8] {
        let raw = Float(value).bitPattern
        return [UInt8(raw & 0xFF), UInt8((raw >> 8) & 0xFF), UInt8((raw >> 16) & 0xFF), UInt8((raw >> 24) & 0xFF)]
    }

    public static func uint8(_ value: UInt8) -> [UInt8] { [value] }
}

public enum SMCDecoder {
    public static func decode(type: String, bytes: [UInt8]) -> Double? {
        func be16() -> UInt16? { bytes.count >= 2 ? UInt16(bytes[0]) << 8 | UInt16(bytes[1]) : nil }
        switch type {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            // Apple Silicon SMC floats are little-endian.
            let raw = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: raw))
        case "ui8 ":
            return bytes.first.map(Double.init)
        case "ui16":
            return be16().map(Double.init)
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            return Double(bytes[0...3].reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
        case "sp78":
            return be16().map { Double(Int16(bitPattern: $0)) / 256.0 }
        case "fpe2":
            return be16().map { Double($0) / 4.0 }
        case "fp88":
            return be16().map { Double($0) / 256.0 }
        default:
            return nil
        }
    }
}

/// Minimal client for the AppleSMC IOKit service. Reads work for any user; writes need root.
public final class SMC {
    private var connection: io_connect_t = 0
    private let lock = NSLock()
    /// Key type and size never change: cache them to halve IOKit calls per read.
    private var infoCache: [UInt32: SMCKeyInfo] = [:]

    public init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    private func call(_ input: inout SMCParamStruct) -> SMCParamStruct? {
        var output = SMCParamStruct()
        var outSize = MemoryLayout<SMCParamStruct>.stride
        let kr = IOConnectCallStructMethod(
            connection, 2, // kSMCHandleYPCEvent
            &input, MemoryLayout<SMCParamStruct>.stride,
            &output, &outSize
        )
        guard kr == kIOReturnSuccess, output.result == 0 else { return nil }
        return output
    }

    private func keyInfo(_ key: UInt32) -> SMCKeyInfo? {
        var input = SMCParamStruct()
        input.key = key
        input.data8 = SMCSelector.getKeyInfo.rawValue
        return call(&input)?.keyInfo
    }

    public func read(_ key: String) -> SMCValue? {
        lock.lock(); defer { lock.unlock() }
        let k = fourCC(key)
        let info: SMCKeyInfo
        if let cached = infoCache[k] {
            info = cached
        } else {
            guard let fetched = keyInfo(k) else { return nil }
            infoCache[k] = fetched
            info = fetched
        }
        var input = SMCParamStruct()
        input.key = k
        input.keyInfo.dataSize = info.dataSize
        input.data8 = SMCSelector.readKey.rawValue
        guard let out = call(&input) else { return nil }
        let size = min(Int(info.dataSize), 32)
        let bytes = withUnsafeBytes(of: out.bytes) { Array($0.prefix(size)) }
        return SMCValue(key: key, type: fourCCString(info.dataType), bytes: bytes)
    }

    public func readDouble(_ key: String) -> Double? {
        read(key)?.doubleValue
    }

    /// Writes raw bytes to a key. Needs root (kIOReturnNotPrivileged otherwise).
    @discardableResult
    public func write(_ key: String, bytes: [UInt8]) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let k = fourCC(key)
        let info: SMCKeyInfo
        if let cached = infoCache[k] {
            info = cached
        } else {
            guard let fetched = keyInfo(k) else { return false }
            infoCache[k] = fetched
            info = fetched
        }
        guard bytes.count == Int(info.dataSize), bytes.count <= 32 else { return false }
        var input = SMCParamStruct()
        input.key = k
        input.keyInfo.dataSize = info.dataSize
        input.data8 = SMCSelector.writeKey.rawValue
        withUnsafeMutableBytes(of: &input.bytes) { raw in
            for (i, b) in bytes.enumerated() { raw[i] = b }
        }
        return call(&input) != nil
    }

    /// Number of keys exposed by the SMC.
    public func keyCount() -> Int {
        Int(readDouble("#KEY") ?? 0)
    }

    public func key(at index: Int) -> String? {
        lock.lock(); defer { lock.unlock() }
        var input = SMCParamStruct()
        input.data8 = SMCSelector.getKeyFromIndex.rawValue
        input.data32 = UInt32(index)
        guard let out = call(&input) else { return nil }
        return fourCCString(out.key)
    }

    public func allKeys() -> [String] {
        (0..<keyCount()).compactMap { key(at: $0) }
    }
}
