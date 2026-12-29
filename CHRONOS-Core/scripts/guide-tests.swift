import Foundation
@main struct GuideTests {
    static func main() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let path=dir.appendingPathComponent("sample.gpx")
        let text="<gpx><trk><trkseg><trkpt lat=\"2.44\" lon=\"-76.61\"/><trkpt lat=\"2.45\" lon=\"-76.61\"/></trkseg><trkseg><trkpt lat=\"3\" lon=\"-76.61\"/><trkpt lat=\"3.01\" lon=\"-76.61\"/></trkseg></trk></gpx>"
        try Data(text.utf8).write(to:path)
        let guide=try AtlasGuide.importGPX(path)
        precondition(guide.points.count==4 && guide.points[2].segment)
        let match=AtlasGuideMath.match(guide.points,latitude:2.445,longitude:-76.61)!
        precondition(match.deviation<1 && match.remaining>1500 && match.remaining<1800)
        let away=AtlasGuideMath.match(guide.points,latitude:2.445,longitude:-76.60)!
        precondition(away.deviation>1000)
        let gap=AtlasGuideMath.match(guide.points,latitude:2.7,longitude:-76.61)!
        precondition(gap.deviation>20000)
        let sample=RouteSample(time:Date(),latitude:2,longitude:-76,elevation:1800,speed:nil,segment:true)
        let sample2=RouteSample(time:Date().addingTimeInterval(1),latitude:2.1,longitude:-76,elevation:nil,speed:nil,segment:false)
        try AtlasGuide.gpx([sample,sample2]).write(to:path)
        let exported=try AtlasGuide.importGPX(path)
        precondition(exported.points.count==2)
        try Data("<gpx><trkpt lat=\"999\" lon=\"0\"/></gpx>".utf8).write(to:path)
        do { _=try AtlasGuide.importGPX(path); fatalError("Invalid GPX accepted") } catch {}
        print("GPX import/export, route deviation, distances and GPS gaps passed")
    }
}
