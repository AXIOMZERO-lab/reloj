import Foundation

@main struct RoutingTests {
    static func main() throws {
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        try AtlasStore.validate(file,package:.routing)
        let a = AtlasRouter.Coordinate(lat:2.44,lon:-76.61)
        let b = AtlasRouter.Coordinate(lat:2.442,lon:-76.61)
        let guide = try AtlasRouter.calculate(from:a,to:b,preference:.balanced,name:"Prueba",file:file)
        precondition(guide.valid && guide.points.count == 4)
        precondition(abs(guide.points[2].longitude - (-76.609)) < 0.000001)
        precondition((guide.routeMeters ?? 0) > 350)
        precondition(!(guide.maneuvers ?? []).isEmpty)
        let decoded = try JSONDecoder().decode(AtlasGuide.self,from:JSONEncoder().encode(guide))
        precondition(decoded.valid && decoded.points.count == 4)
        do {
            _ = try AtlasRouter.calculate(from:b,to:a,preference:.paved,name:"Reversa",file:file)
            fatalError("Allowed a prohibited direction")
        } catch AtlasRouter.Failure.noRoute {}
        do {
            _ = try AtlasRouter.calculate(from:.init(lat:3,lon:-76),to:b,preference:.rural,name:"Lejano",file:file)
            fatalError("Accepted a distant snap")
        } catch AtlasRouter.Failure.noRoad {}
        print("Offline route: prohibited turn, one-way, snap limit, encoded guide OK")
    }
}
