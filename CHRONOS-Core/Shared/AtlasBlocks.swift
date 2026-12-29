import Foundation
import Compression
import CryptoKit

struct AtlasBlock: Codable {
    static let bytes = 8 * 1024 * 1024
    static let maximumSize: Int64 = 20 * 1024 * 1024 * 1024
    let id: String
    let total: Int64
    let index: Int
    let rawCount: Int
    let digest: String
    let compressed: Bool
    var package: AtlasPackage? = nil
    var target: AtlasPackage { package ?? .roads }

    static func count(_ size: Int64) -> Int {
        Int((size + Int64(bytes) - 1) / Int64(bytes))
    }
    static func length(total: Int64, index: Int) -> Int {
        guard total > 0, total <= maximumSize, index >= 0, index < count(total) else { return 0 }
        return Int(min(Int64(bytes), total - Int64(index) * Int64(bytes)))
    }
    var valid: Bool {
        UUID(uuidString: id) != nil && rawCount > 0 && rawCount == Self.length(total: total, index: index) && digest.count == 64
    }
    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func read(_ url: URL, index: Int, total: Int64) throws -> Data {
        let n = length(total: total, index: index)
        guard n > 0 else { throw AtlasBlockError.invalid }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(index) * UInt64(bytes))
        guard let data = try handle.read(upToCount: n), data.count == n else { throw AtlasBlockError.invalid }
        return data
    }
    static func encode(_ raw: Data) -> (Data, Bool) {
        var packed = Data(count: raw.count)
        let capacity = raw.count
        let n = packed.withUnsafeMutableBytes { dst in
            raw.withUnsafeBytes { src in
                guard let d = dst.bindMemory(to: UInt8.self).baseAddress,
                      let s = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(d, capacity, s, capacity, nil, COMPRESSION_LZFSE)
            }
        }
        if n > 0, n < raw.count {
            packed.count = n
            return (packed, true)
        }
        return (raw, false)
    }
    func decode(_ packed: Data) throws -> Data {
        guard valid, packed.count > 0, packed.count <= rawCount else { throw AtlasBlockError.invalid }
        let raw: Data
        if compressed {
            let capacity = rawCount + 1
            var output = Data(count: capacity)
            let n = output.withUnsafeMutableBytes { dst in
                packed.withUnsafeBytes { src in
                    guard let d = dst.bindMemory(to: UInt8.self).baseAddress,
                          let s = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(d, capacity, s, packed.count, nil, COMPRESSION_LZFSE)
                }
            }
            guard n == rawCount else { throw AtlasBlockError.invalid }
            output.count = n
            raw = output
        } else { raw = packed }
        guard raw.count == rawCount, Self.hash(raw) == digest else { throw AtlasBlockError.invalid }
        return raw
    }
}

enum AtlasBlockError: LocalizedError {
    case invalid, space, order, cancelled, missing
    var errorDescription: String? {
        switch self {
        case .invalid: return "Bloque de mapa inválido"
        case .space: return "Espacio disponible insuficiente"
        case .order: return "Bloque fuera de orden; reanuda la transferencia"
        case .cancelled: return "Transferencia cancelada"
        case .missing: return "Archivo original no disponible"
        }
    }
}

struct AtlasCheckpoint: Codable, Equatable {
    let id: String
    let total: Int64
    var next: Int = 0
    var paused = false
    var package: AtlasPackage? = nil
    var target: AtlasPackage { package ?? .roads }
    var committed: Int64 { min(total, Int64(next) * Int64(AtlasBlock.bytes)) }
    var complete: Bool { next == AtlasBlock.count(total) }
    var valid: Bool {
        UUID(uuidString: id) != nil && total > 0 && total <= AtlasBlock.maximumSize &&
            next >= 0 && next <= AtlasBlock.count(total)
    }
}

enum AtlasBlockDisk {
    static let fm = FileManager.default
    static var root: URL { AtlasStore.file.deletingLastPathComponent().appendingPathComponent("Transfer", isDirectory: true) }
    static func prepare() throws {
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        markExcluded(root)
    }
    static func size(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
    static func available() -> Int64 {
        let attrs = try? fm.attributesOfFileSystem(forPath: root.path)
        return (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
    }
    static func markExcluded(_ url: URL) {
        var u = url
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
    }
    static func remove(_ url: URL) { try? fm.removeItem(at: url) }
}

