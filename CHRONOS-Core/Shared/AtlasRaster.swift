import Foundation
import SQLite3
import CoreGraphics
import ImageIO
import SwiftUI

struct AtlasRasterTile: @unchecked Sendable {
    let image: CGImage
    let origin: AtlasPoint
    let span: Double
}
struct AtlasRasterResult: Sendable {
    var tiles: [AtlasRasterTile] = []
    var attribution = ""
}

enum AtlasRaster {
    // MBTiles stores TMS (bottom-origin) rows. Atlas uses XYZ (top-origin).
    static func read(_ package: AtlasPackage, center: AtlasPoint, radius: Double, zoom: Double) throws -> AtlasRasterResult {
        let db = try AtlasStore.open(AtlasStore.url(package))
        defer { sqlite3_close(db) }
        sqlite3_progress_handler(db, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        var result = AtlasRasterResult()
        result.attribution = AtlasStore.rasterMetadata(db, key: "attribution") ?? ""
        let maxZoom = min(22, Int(AtlasStore.rasterMetadata(db, key: "maxzoom") ?? "") ?? 22)
        let minZoom = max(0, Int(AtlasStore.rasterMetadata(db, key: "minzoom") ?? "") ?? 0)
        let z = min(maxZoom, max(minZoom, Int(zoom.rounded(.down))))
        guard (0...22).contains(z), minZoom <= maxZoom else { return result }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, "SELECT tile_data FROM tiles WHERE zoom_level=? AND tile_column=? AND tile_row=? AND length(tile_data)<=2000000 LIMIT 1", -1, &statement, nil) == SQLITE_OK else { throw AtlasStore.Failure.invalid }
        // Try coarse coverage when a higher zoom isn't packaged. Bound tile count and decoded memory.
        for level in stride(from: z, through: minZoom, by: -1) {
            if Task.isCancelled { throw CancellationError() }
            let count = 1 << level
            let span = AtlasPoint.world / Double(count)
            let minX = max(0, Int(floor((center.x-radius)/span))), maxX = min(count-1, Int(floor((center.x+radius)/span)))
            let minY = max(0, Int(floor((center.y-radius)/span))), maxY = min(count-1, Int(floor((center.y+radius)/span)))
            guard minX <= maxX, minY <= maxY, (maxX-minX+1)*(maxY-minY+1) <= 36 else { continue }
            for x in minX...maxX { for y in minY...maxY {
                if Task.isCancelled { throw CancellationError() }
                sqlite3_reset(statement)
                sqlite3_bind_int(statement,1,Int32(level))
                sqlite3_bind_int(statement,2,Int32(x))
                sqlite3_bind_int(statement,3,Int32(count-1-y))
                guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement,0) else { continue }
                let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement,0)))
                guard let source = CGImageSourceCreateWithData(data as CFData,nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceThumbnailMaxPixelSize:256
                      ] as CFDictionary) else { continue }
                result.tiles.append(AtlasRasterTile(image:image,origin:AtlasPoint(x:Double(x)*span,y:Double(y)*span),span:span))
            } }
            if !result.tiles.isEmpty { return result }
        }
        return result
    }
    static func paint(_ tiles: [AtlasRasterTile], in context: GraphicsContext, point: (AtlasPoint)->CGPoint, factor: Double) {
        for tile in tiles {
            let p = point(tile.origin), side = tile.span * factor
            context.draw(Image(decorative: tile.image, scale: 1), in: CGRect(x:p.x,y:p.y,width:side,height:side))
        }
    }
}
