import Foundation
import SQLite3

struct AtlasFeature: Sendable {
    let kind: Int
    let parts: [[AtlasPoint]]
}

enum AtlasFeatures {
    static func decode(_ data: Data) -> [[AtlasPoint]]? {
        guard data.count >= 4 && data.count <= 250_004 else { return nil }
        let bytes=[UInt8](data)
        var offset=0
        func read() -> Int? {
            guard offset+4<=bytes.count else { return nil }
            let value=Int(bytes[offset]) | (Int(bytes[offset+1])<<8) | (Int(bytes[offset+2])<<16) | (Int(bytes[offset+3])<<24)
            offset+=4; return value
        }
        guard let count=read(), (1...4000).contains(count) else { return nil }
        var parts=[[AtlasPoint]]()
        var total=0
        for _ in 0..<count {
            guard let n=read(), n>=2, n<=25000-total, n<=(bytes.count-offset)/8 else { return nil }
            var points=[AtlasPoint](); points.reserveCapacity(n)
            for _ in 0..<n {
                guard let x=read(),let y=read(),x<=Int(AtlasPoint.world),y<=Int(AtlasPoint.world) else { return nil }
                points.append(AtlasPoint(x:Double(x),y:Double(y)))
            }
            total+=n; parts.append(points)
        }
        return offset==bytes.count ? parts : nil
    }
    static func read(center:AtlasPoint,radius:Double,zoom:Double,limit:Int=1000,fileURL:URL=AtlasStore.file) throws -> [AtlasFeature] {
        let db=try AtlasStore.open(fileURL)
        defer { sqlite3_close(db) }
        guard AtlasStore.detailed(db) else { return [] }
        sqlite3_progress_handler(db,1000,{ _ in Task.isCancelled ? 1 : 0 },nil)
        var stmt:OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        // Spatial index, explicit zoom and per-kind limits keep large towns bounded on Watch.
        let sql="SELECT f.kind,f.geometry FROM feature_bounds b JOIN features f ON f.id=b.id WHERE b.minx<=? AND b.maxx>=? AND b.miny<=? AND b.maxy>=? AND f.minzoom<=? AND f.kind=? ORDER BY f.weight DESC LIMIT ?"
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil)==SQLITE_OK else { throw AtlasStore.Failure.invalid }
        var result=[AtlasFeature]()
        var vertices=0
        for kind in 1...6 {
            sqlite3_reset(stmt)
            let bounds=[Int(center.x+radius),Int(center.x-radius),Int(center.y+radius),Int(center.y-radius),Int(zoom),kind,kind == 6 ? limit : max(50,limit/4)]
            for (i,v) in bounds.enumerated() { sqlite3_bind_int(stmt,Int32(i+1),Int32(v)) }
            while true {
                if Task.isCancelled { throw CancellationError() }
                let rc=sqlite3_step(stmt)
                if rc==SQLITE_DONE { break }
                if rc==SQLITE_INTERRUPT { throw CancellationError() }
                guard rc==SQLITE_ROW else { throw AtlasStore.Failure.invalid }
                guard let raw=sqlite3_column_blob(stmt,1) else { continue }
                let n=Int(sqlite3_column_bytes(stmt,1))
                guard n>0,n<=250004, let parts=decode(Data(bytes:raw,count:n)) else { continue }
                let count=parts.reduce(0) { $0+$1.count }
                // Reserve budget for road and label overlays. Don't draw partially decoded rings.
                guard vertices+count <= 65000 else { continue }
                vertices+=count
                result.append(AtlasFeature(kind:kind,parts:parts))
            }
        }
        return result
    }
}
