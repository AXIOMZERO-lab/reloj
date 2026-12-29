import Foundation
import SQLite3

struct AtlasPoint: Equatable, Sendable {
    static let world = 16_777_216.0
    let x: Double
    let y: Double
    init(x: Double, y: Double) { self.x = x; self.y = y }
    init(latitude: Double, longitude: Double) {
        let lat = min(85.05112878, max(-85.05112878, latitude)) * .pi / 180
        x = (longitude + 180) / 360 * Self.world
        y = (1 - log(tan(lat) + 1 / cos(lat)) / .pi) / 2 * Self.world
    }
}

struct AtlasRoad: Sendable {
    let a: AtlasPoint
    let b: AtlasPoint
    let kind: Int
    var surface: Int = 0
}

enum AtlasPackage: String, Codable, Sendable {
    case roads, places, satellite, terrain, routing
    static let rasterPackages: [AtlasPackage] = [.satellite, .terrain]
    var isRaster: Bool { Self.rasterPackages.contains(self) }
    var filename: String {
        switch self {
        case .roads: return "Colombia.atlas"
        case .places: return "Colombia.places"
        case .satellite: return "Colombia.satellite.mbtiles"
        case .terrain: return "Colombia.terrain.mbtiles"
        case .routing: return "Colombia.routing"
        }
    }
    var title: String {
        switch self {
        case .roads: return "Mapa vial"
        case .places: return "Calles y lugares"
        case .satellite: return "Satélite"
        case .terrain: return "Relieve"
        case .routing: return "Navegación offline"
        }
    }
    static func from(filename: String) -> AtlasPackage? {
        let name = filename.lowercased()
        if name.hasSuffix(".atlas") { return .roads }
        if name.hasSuffix(".places") { return .places }
        if name.hasSuffix(".routing") { return .routing }
        if name.hasSuffix(".satellite.mbtiles") { return .satellite }
        if name.hasSuffix(".terrain.mbtiles") { return .terrain }
        return nil
    }
}

enum AtlasStore {
    private static let storageLock = NSLock()
    static let tile = 4096
    static let filename = "Colombia.atlas"
    static var file: URL { url(.roads) }
    static func url(_ package: AtlasPackage) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Atlas", isDirectory: true).appendingPathComponent(package.filename)
    }
    static var installed: Bool { installed(.roads) }
    static func installed(_ package: AtlasPackage) -> Bool { FileManager.default.fileExists(atPath: url(package).path) }
    static var size: String { size(.roads) }
    static func size(_ package: AtlasPackage) -> String {
        guard let n = try? url(package).resourceValues(forKeys: [.fileSizeKey]).fileSize else { return "Sin mapa" }
        return ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }
    static func open(_ url: URL) throws -> OpaquePointer {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            throw Failure.invalid
        }
        return db
    }
    enum Failure: LocalizedError {
        case invalid
        var errorDescription: String? { "Paquete Atlas inválido o incompatible." }
    }
    static func validate(_ url: URL, package: AtlasPackage = .roads) throws {
        let db = try open(url)
        defer { sqlite3_close(db) }
        if package == .routing {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db,"SELECT value FROM atlas_meta WHERE key='format'",-1,&stmt,nil)==SQLITE_OK,
                  sqlite3_step(stmt)==SQLITE_ROW,let fmt=sqlite3_column_text(stmt,0),String(cString:fmt)=="chronos-routing-1" else { throw Failure.invalid }
            var graph:OpaquePointer?
            defer { sqlite3_finalize(graph) }
            guard sqlite3_prepare_v2(db,"SELECT e.dst,e.way,n.lat,n.lon FROM edges e JOIN nodes n ON n.id=e.src JOIN node_bounds b ON b.id=n.id LIMIT 1",-1,&graph,nil)==SQLITE_OK,
                  sqlite3_step(graph)==SQLITE_ROW else { throw Failure.invalid }
            return
        }
        if package.isRaster {
            guard let format = rasterMetadata(db, key: "format"), ["png","jpg","jpeg","webp"].contains(format.lowercased()),
                  let attribution = rasterMetadata(db, key: "attribution"), !attribution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.invalid }
            var tile: OpaquePointer?
            defer { sqlite3_finalize(tile) }
            guard sqlite3_prepare_v2(db, "SELECT zoom_level,tile_column,tile_row,tile_data FROM tiles WHERE length(tile_data)>0 LIMIT 1", -1, &tile, nil) == SQLITE_OK,
                  sqlite3_step(tile) == SQLITE_ROW else { throw Failure.invalid }
            return
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value FROM atlas_meta WHERE key='format'", -1, &stmt, nil) == SQLITE_OK else { throw Failure.invalid }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let value = sqlite3_column_text(stmt, 0),
              (package == .roads ? ["chronos-atlas-1","chronos-atlas-2"].contains(String(cString:value)) : String(cString:value) == "chronos-places-1") else { throw Failure.invalid }
        if package == .roads && String(cString:value) == "chronos-atlas-2" {
            var check: OpaquePointer?
            defer { sqlite3_finalize(check) }
            guard sqlite3_prepare_v2(db, "SELECT f.geometry FROM features f JOIN feature_bounds b ON b.id=f.id LIMIT 1", -1, &check, nil) == SQLITE_OK,
                  sqlite3_step(check) == SQLITE_ROW else { throw Failure.invalid }
            var surface: OpaquePointer?
            defer { sqlite3_finalize(surface) }
            guard sqlite3_prepare_v2(db,"SELECT surface FROM roads LIMIT 1",-1,&surface,nil) == SQLITE_OK,
                  sqlite3_step(surface) == SQLITE_ROW else { throw Failure.invalid }
        }
        var roads: OpaquePointer?
        defer { sqlite3_finalize(roads) }
        let query = package == .roads ? "SELECT tx,ty,kind,x1,y1,x2,y2 FROM roads LIMIT 1" : "SELECT id,name,search,kind,x,y,tx,ty FROM places LIMIT 1"
        guard sqlite3_prepare_v2(db, query, -1, &roads, nil) == SQLITE_OK,
              sqlite3_step(roads) == SQLITE_ROW else { throw Failure.invalid }
    }
    static func detailed(_ db: OpaquePointer) -> Bool {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db,"SELECT value FROM atlas_meta WHERE key='format'",-1,&stmt,nil) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW, let value=sqlite3_column_text(stmt,0) else { return false }
        return String(cString:value) == "chronos-atlas-2"
    }
    static func rasterMetadata(_ db: OpaquePointer, key: String) -> String? {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT value FROM metadata WHERE name=? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(stmt, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(stmt) == SQLITE_ROW, let value = sqlite3_column_text(stmt, 0) else { return nil }
        return String(cString: value)
    }
    static func cleanInterruptedImports() {
        storageLock.lock()
        defer { storageLock.unlock() }
        cleanStagingLocked()
    }

    private static func cleanStagingLocked() {
        let dir = file.deletingLastPathComponent()
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for url in urls where UUID(uuidString: url.lastPathComponent) != nil ||
            url.lastPathComponent.hasPrefix(".atlas-import-") {
            try? fm.removeItem(at: url)
        }
    }

    static func remove(_ package: AtlasPackage = .roads) throws {
        let file = url(package)
        storageLock.lock()
        defer { storageLock.unlock() }
        cleanStagingLocked()
        if installed(package) { try FileManager.default.removeItem(at: file) }
    }

    // The completed partial is on the same volume: move it instead of duplicating it.
    static func adopt(_ source: URL, package: AtlasPackage = .roads) throws {
        let file = url(package)
        storageLock.lock()
        defer { storageLock.unlock() }
        try validate(source, package: package)
        let fm = FileManager.default
        if installed(package) { _ = try fm.replaceItemAt(file, withItemAt: source) }
        else { try fm.moveItem(at: source, to: file) }
        var excluded = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
    }

    static func install(_ source: URL, package: AtlasPackage = .roads) throws {
        let file = url(package)
        storageLock.lock()
        defer { storageLock.unlock() }
        cleanStagingLocked()
        try validate(source, package: package)
        let fm = FileManager.default
        let dir = file.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let staging = dir.appendingPathComponent(".atlas-import-" + UUID().uuidString)
        defer { try? fm.removeItem(at: staging) }
        try fm.copyItem(at: source, to: staging)
        try validate(staging, package: package)
        if installed(package) { _ = try fm.replaceItemAt(file, withItemAt: staging) }
        else { try fm.moveItem(at: staging, to: file) }
        var excluded = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
    }
    static func roads(center: AtlasPoint, radius: Double, kind: Int, fileURL: URL = AtlasStore.file) throws -> [AtlasRoad] {
        let db = try open(fileURL); defer { sqlite3_close(db) }
        // Interrupt SQLite's internal sort/scan too, not just the Swift row loop.
        sqlite3_progress_handler(db, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        defer { sqlite3_progress_handler(db, 0, nil, nil) }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let material = detailed(db) ? "surface" : "0"
        let sql = "SELECT DISTINCT kind,x1,y1,x2,y2,\(material) FROM roads WHERE tx BETWEEN ? AND ? AND ty BETWEEN ? AND ? AND kind<=? AND max(x1,x2)>=? AND min(x1,x2)<=? AND max(y1,y2)>=? AND min(y1,y2)<=? ORDER BY kind LIMIT 9001"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw Failure.invalid }
        let bounds = [Int((center.x-radius)/Double(tile)), Int((center.x+radius)/Double(tile)),
                      Int((center.y-radius)/Double(tile)), Int((center.y+radius)/Double(tile)), kind, Int(center.x-radius), Int(center.x+radius), Int(center.y-radius), Int(center.y+radius)]
        for (i, v) in bounds.enumerated() { sqlite3_bind_int(stmt, Int32(i+1), Int32(v)) }
        var result = [AtlasRoad]()
        while true {
            if Task.isCancelled { throw CancellationError() }
            let code = sqlite3_step(stmt)
            if code == SQLITE_DONE { return result }
            if code == SQLITE_INTERRUPT { throw CancellationError() }
            guard code == SQLITE_ROW else { throw Failure.invalid }
            func n(_ i: Int32) -> Double { Double(sqlite3_column_int(stmt, i)) }
            let a = AtlasPoint(x: n(1), y: n(2)), b = AtlasPoint(x: n(3), y: n(4))
            if max(a.x,b.x) >= center.x-radius && min(a.x,b.x) <= center.x+radius &&
                max(a.y,b.y) >= center.y-radius && min(a.y,b.y) <= center.y+radius {
                result.append(AtlasRoad(a: a, b: b, kind: Int(n(0)), surface: Int(n(5))))
            }
        }
    }
}




