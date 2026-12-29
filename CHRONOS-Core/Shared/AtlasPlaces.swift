import Foundation
import SQLite3

enum AtlasLayer: String, CaseIterable, Identifiable {
    case streets, rural, driving, night, satellite, hybrid, terrain
    var id: String { rawValue }
    var title: String {
        switch self {
        case .streets: return "Calles"
        case .rural: return "Rural"
        case .night: return "Nocturno"
        case .driving: return "Conducción"
        case .satellite: return "Satélite"
        case .hybrid: return "Híbrido"
        case .terrain: return "Relieve"
        }
    }
    var raster: AtlasPackage? {
        switch self {
        case .satellite, .hybrid: return .satellite
        case .terrain: return .terrain
        default: return nil
        }
    }
    var showRoads: Bool { self != .satellite }
    var showLabels: Bool { self == .streets || self == .rural || self == .night || self == .hybrid || self == .terrain }
    static var available: [Self] { allCases.filter { $0.raster.map { AtlasStore.installed($0) } ?? true } }
    func maxRoadKind(at zoom: Double) -> Int {
        if zoom <= 10 { return 2 }
        if zoom <= 12 { return 3 }
        if self == .rural { return 5 }
        if zoom <= 13 { return 3 }
        return self == .driving ? 4 : 5
    }
}

struct AtlasPlace: Identifiable, Sendable {
    let id: Int64
    let name: String
    let kind: Int
    let point: AtlasPoint
    var category: String {
        switch kind {
        case 1: return "Localidad"
        case 2,3: return "Vía"
        case 4: return "Combustible"
        case 5: return "Estacionamiento"
        case 6: return "Salud"
        case 7: return "Comida"
        case 8: return "Policía"
        case 9: return "Taller"
        default: return "Turismo"
        }
    }
}

enum AtlasPlaces {
    private static func query(_ sql: String, bind: (OpaquePointer) -> Void) throws -> [AtlasPlace] {
        let db = try AtlasStore.open(AtlasStore.url(.places))
        defer { sqlite3_close(db) }
        sqlite3_progress_handler(db, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw AtlasStore.Failure.invalid }
        bind(statement)
        var result = [AtlasPlace]()
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return result }
            if code == SQLITE_INTERRUPT || Task.isCancelled { throw CancellationError() }
            guard code == SQLITE_ROW, let name = sqlite3_column_text(statement, 1) else { throw AtlasStore.Failure.invalid }
            result.append(AtlasPlace(id: sqlite3_column_int64(statement,0), name: String(cString:name),
                                     kind: Int(sqlite3_column_int(statement,2)),
                                     point: AtlasPoint(x:sqlite3_column_double(statement,3),y:sqlite3_column_double(statement,4))))
        }
    }
    static func labels(center: AtlasPoint, radius: Double, zoom: Double) throws -> [AtlasPlace] {
        let maxKind = zoom < 13 ? 1 : zoom < 15 ? 2 : zoom < 16 ? 3 : 10
        let tile = Double(AtlasStore.tile)
        let bounds = [Int((center.x-radius)/tile), Int((center.x+radius)/tile),
                      Int((center.y-radius)/tile), Int((center.y+radius)/tile),
                      maxKind, Int(center.x-radius), Int(center.x+radius),
                      Int(center.y-radius), Int(center.y+radius)]
        return try query("SELECT id,name,kind,x,y FROM places WHERE tx BETWEEN ? AND ? AND ty BETWEEN ? AND ? AND kind<=? AND x BETWEEN ? AND ? AND y BETWEEN ? AND ? ORDER BY kind,id LIMIT 500") { stmt in
            for (index,value) in bounds.enumerated() { sqlite3_bind_int(stmt,Int32(index+1),Int32(value)) }
        }
    }
    static func search(_ text: String, near: AtlasPoint) throws -> [AtlasPlace] {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "es_CO")).lowercased()
        guard value.count >= 2 else { return [] }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        let rows = try query("SELECT id,name,kind,x,y FROM places WHERE search>=? AND search<? ORDER BY (x-?)*(x-?)+(y-?)*(y-?),kind LIMIT 300") { stmt in
            sqlite3_bind_text(stmt,1,value,-1,transient)
            sqlite3_bind_text(stmt,2,value+"\u{10FFFF}",-1,transient)
            sqlite3_bind_double(stmt,3,near.x); sqlite3_bind_double(stmt,4,near.x)
            sqlite3_bind_double(stmt,5,near.y); sqlite3_bind_double(stmt,6,near.y)
        }
        var seen = Set<String>()
        return Array(rows.filter { place in
            seen.insert("\(place.name):\(place.kind):\(Int(place.point.x)/512):\(Int(place.point.y)/512)").inserted
        }.prefix(35))
    }
}


