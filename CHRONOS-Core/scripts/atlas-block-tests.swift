import Foundation

@main struct AtlasBlockTests {
    static func main() throws {
        let raw = Data(repeating: 42, count: 100_000)
        let (packed, compression) = AtlasBlock.encode(raw)
        precondition(compression && packed.count < raw.count)
        let block = AtlasBlock(id: UUID().uuidString, total: Int64(raw.count), index: 0,
                               rawCount: raw.count, digest: AtlasBlock.hash(raw), compressed: compression)
        let decoded = try block.decode(packed)
        precondition(decoded == raw)
        var corrupted = packed
        corrupted[0] ^= 0xFF
        do { _ = try block.decode(corrupted); fatalError("Corrupted block accepted") }
        catch { }
        let size = Int64(AtlasBlock.bytes) * 2 + 123
        var state = AtlasCheckpoint(id: block.id, total: size)
        precondition(state.valid && AtlasBlock.count(size) == 3)
        state.next = 2
        precondition(state.committed == Int64(AtlasBlock.bytes) * 2 && !state.complete)
        precondition(AtlasBlock.length(total: size, index: 2) == 123)
        state.next += 1
        precondition(state.complete && state.committed == size)
        let encoded = try JSONEncoder().encode(state)
        let resumed = try JSONDecoder().decode(AtlasCheckpoint.self, from: encoded)
        precondition(resumed == state)
        precondition(resumed.target == .roads)
        let sidecar = AtlasCheckpoint(id: block.id, total: size, package: .places)
        let sidecarDecoded = try JSONDecoder().decode(AtlasCheckpoint.self, from: JSONEncoder().encode(sidecar))
        precondition(sidecarDecoded.target == .places && sidecarDecoded == sidecar)
        precondition(AtlasStore.url(.roads) != AtlasStore.url(.places))
        if CommandLine.arguments.count > 1 {
            let fixture=URL(fileURLWithPath:CommandLine.arguments[1])
            try AtlasStore.validate(fixture, package:.satellite)
            try AtlasStore.validate(fixture, package:.terrain)
            do { try AtlasStore.validate(fixture, package:.roads); fatalError("Raster accepted as vector road database") } catch {}
        }
        precondition(AtlasPackage.from(filename:"Colombia.satellite.mbtiles") == .satellite)
        precondition(AtlasPackage.from(filename:"Colombia.terrain.mbtiles") == .terrain)
        if CommandLine.arguments.count > 2 {
            let fixture=URL(fileURLWithPath:CommandLine.arguments[2])
            try AtlasStore.validate(fixture)
            let roads=try AtlasStore.roads(center:AtlasPoint(x:120,y:120),radius:100,kind:5,fileURL:fixture)
            precondition(roads.count==1 && roads.first?.surface==2)
            let features=try AtlasFeatures.read(center:AtlasPoint(x:120,y:120),radius:100,zoom:18,fileURL:fixture)
            precondition(features.count==2 && features.first?.kind==3 && features.first?.parts.count==2)
            precondition(AtlasFeatures.decode(Data([255,255,255,255]))==nil)
        }
        print("Atlas compression, hashes, checkpoint and last block tests passed")
    }
}



