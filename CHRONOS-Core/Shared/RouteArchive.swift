import Foundation

struct RouteSample: Codable, Equatable {
    let time: Date
    let latitude: Double
    let longitude: Double
    let elevation: Double?
    let speed: Double?
    let segment: Bool // true starts a new line after a GPS gap
    var valid: Bool { latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude) }
}

enum RouteArchive {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Routes", isDirectory: true)
    }
    static func url(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".route") }
    static func exists(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: url(id).path) }
    static func append(_ points: [RouteSample], id: UUID) throws {
        guard !points.isEmpty else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = url(id)
        if !fm.fileExists(atPath: file.path) { try Data().write(to: file, options: .atomic) }
        var data = Data()
        let encoder = JSONEncoder()
        for point in points where point.valid {
            // The initial newline also isolates a damaged final line following a power loss.
            data.append(10); data.append(try encoder.encode(point))
        }
        data.append(10)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
        try handle.synchronize()
    }
    static func decode(_ data: Data) -> [RouteSample] {
        let decoder = JSONDecoder()
        var points: [RouteSample] = []
        for line in data.split(separator: 10) {
            guard let point = try? decoder.decode(RouteSample.self, from: Data(line)), point.valid,
                  points.last.map({ point.time > $0.time }) ?? true else { continue }
            points.append(point)
        }
        return points
    }
    static func read(_ id: UUID) -> [RouteSample] {
        guard let data = try? Data(contentsOf: url(id), options: .mappedIfSafe) else { return [] }
        return decode(data)
    }
    static func receive(_ source: URL, id: UUID) throws {
        let fm = FileManager.default
        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 32_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        let data = try Data(contentsOf: source, options: .mappedIfSafe)
        guard !decode(data).isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url(id), options: .atomic)
    }
    static func remove(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }
}

// Pure state machine, tested independently of CoreLocation.
struct AutoRideGate {
    enum Event: Equatable { case none, start, finish }
    private var start: Date?
    private var stop: Date?
    private var previous: Date?
    private var count = 0

    mutating func reset() { start = nil; stop = nil; previous = nil; count = 0 }
    mutating func observe(time: Date, kmh: Double?, automaticRide: Bool) -> Event {
        guard let kmh, kmh.isFinite, kmh >= 0 else { reset(); return .none }
        if let previous, time.timeIntervalSince(previous) <= 0 || time.timeIntervalSince(previous) > 15 { reset() }
        previous = time
        if automaticRide {
            start = nil; count = 0
            if kmh <= 2 {
                if stop == nil { stop = time }
                if let stop, time.timeIntervalSince(stop) >= 180 { reset(); return .finish }
            } else { stop = nil }
        } else {
            stop = nil
            if kmh >= 18 {
                if start == nil { start = time }
                count += 1
                if let start, count >= 3, time.timeIntervalSince(start) >= 12 { reset(); return .start }
            } else { start = nil; count = 0 }
        }
        return .none
    }
}
