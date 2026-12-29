import Foundation

struct AtlasGuide: Codable, Sendable {
    struct Point: Codable, Sendable {
        let latitude: Double
        let longitude: Double
        let segment: Bool
        var valid: Bool { latitude.isFinite && longitude.isFinite && (-85...85).contains(latitude) && (-180...180).contains(longitude) }
    }
    struct Maneuver: Codable, Sendable {
        let distance: Double
        let direction: String
        let road: String?
    }
    let id: UUID
    let name: String
    let points: [Point]
    var maneuvers: [Maneuver]? = nil
    var routeMeters: Double? = nil
    var originSnap: Double? = nil
    var destinationSnap: Double? = nil
    var valid: Bool { (2...30000).contains(points.count) && points.allSatisfy(\.valid) && !name.isEmpty && name.count <= 160 && points.dropFirst().contains { !$0.segment } }
    static var file: URL {
        RouteArchive.directory.deletingLastPathComponent().appendingPathComponent("AtlasGuide.json")
    }
    static func read() -> Self? {
        guard let data = try? Data(contentsOf: file), let guide = try? JSONDecoder().decode(Self.self, from:data), guide.valid else { return nil }
        return guide
    }
    func save() throws {
        guard valid else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at:fileDirectory, withIntermediateDirectories:true)
        try JSONEncoder().encode(self).write(to:Self.file, options:.atomic)
    }
    private var fileDirectory: URL { Self.file.deletingLastPathComponent() }
    static func remove() throws {
        if FileManager.default.fileExists(atPath:file.path) { try FileManager.default.removeItem(at:file) }
    }
    static func receive(_ source: URL) throws -> Self {
        let size = try source.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 5_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        let guide = try JSONDecoder().decode(Self.self,from:Data(contentsOf:source))
        try guide.save()
        return guide
    }
    static func importGPX(_ source: URL) throws -> Self {
        let size = try source.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 8_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        let parser = XMLParser(data:try Data(contentsOf:source))
        let delegate = GPXReader()
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), !delegate.invalid else { throw CocoaError(.fileReadCorruptFile) }
        let guide = Self(id:UUID(), name:String(source.deletingPathExtension().lastPathComponent.prefix(160)), points:delegate.points)
        guard guide.valid else { throw CocoaError(.fileReadCorruptFile) }
        return guide
    }
    static func gpx(_ points: [RouteSample]) -> Data {
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><gpx version=\"1.1\" creator=\"AXIORVAN\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><trkseg>"
        let formatter = ISO8601DateFormatter()
        var first = true
        for p in points where p.valid {
            if !first && p.segment { xml += "</trkseg><trkseg>" }
            first = false
            xml += "<trkpt lat=\"\(p.latitude)\" lon=\"\(p.longitude)\">"
            if let elevation=p.elevation, elevation.isFinite { xml += "<ele>\(elevation)</ele>" }
            xml += "<time>\(formatter.string(from:p.time))</time></trkpt>"
        }
        xml += "</trkseg></trk></gpx>"
        return Data(xml.utf8)
    }
}
private final class GPXReader: NSObject, XMLParserDelegate {
    var points = [AtlasGuide.Point]()
    var invalid = false
    private var breakNext = true
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String:String]) {
        let element = elementName.split(separator:":").last.map(String.init) ?? elementName
        if element == "trkseg" || element == "rte" { breakNext = true }
        guard element == "trkpt" || element == "rtept" else { return }
        guard points.count < 30000, let rawLat=attributeDict["lat"], let rawLon=attributeDict["lon"], let lat=Double(rawLat), let lon=Double(rawLon) else { invalid=true; parser.abortParsing(); return }
        let p=AtlasGuide.Point(latitude:lat,longitude:lon,segment:breakNext)
        guard p.valid else { invalid=true; parser.abortParsing(); return }
        points.append(p); breakNext=false
    }
}

struct AtlasGuideMatch: Equatable {
    let deviation: Double
    let remaining: Double
    var along: Double = 0
}
enum AtlasGuideMath {
    // Closest segment in local metric coordinates; never bridge breaks in GPX.
    static func match(_ points:[AtlasGuide.Point], latitude:Double, longitude:Double) -> AtlasGuideMatch? {
        guard latitude.isFinite, longitude.isFinite, points.count >= 2 else { return nil }
        let scale = 111_195.0
        let cosLat = cos(latitude * .pi/180)
        func xy(_ p:AtlasGuide.Point) -> (Double,Double) {
            let delta = (p.longitude-longitude+540).truncatingRemainder(dividingBy:360)-180
            return (delta*scale*cosLat,(p.latitude-latitude)*scale)
        }
        var best = Double.infinity, along = 0.0, total = 0.0
        for i in 1..<points.count where !points[i].segment {
            let a=xy(points[i-1]), b=xy(points[i]), dx=b.0-a.0, dy=b.1-a.1, length=hypot(dx,dy)
            guard length > 0 else { continue }
            let fraction=min(1,max(0,-(a.0*dx+a.1*dy)/(length*length)))
            let distance=hypot(a.0+fraction*dx,a.1+fraction*dy)
            if distance < best { best=distance; along=total+fraction*length }
            total += length
        }
        guard best.isFinite else { return nil }
        return AtlasGuideMatch(deviation:best,remaining:max(0,total-along),along:along)
    }
}

