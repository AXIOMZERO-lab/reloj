import Foundation

@main struct MotoTests {
    static func check(_ condition: @autoclosure () -> Bool, _ label: String) {
        if !condition() { fatalError("FAIL: " + label) }
    }
    static func near(_ a: Double, _ b: Double) -> Bool { abs(a-b) < 0.001 }
    static func main() {
        var auto = AutoRideGate()
        let autoTime = Date(timeIntervalSince1970: 10_000)
        for second in 0...12 {
            let event = auto.observe(time: autoTime.addingTimeInterval(Double(second)), kmh: 25, automaticRide: false)
            check(event == (second == 12 ? .start : .none), "automatic start threshold")
        }
        for second in 13...30 {
            check(auto.observe(time: autoTime.addingTimeInterval(Double(second)), kmh: 0, automaticRide: true) == .none, "red light not end")
        }
        check(auto.observe(time: autoTime.addingTimeInterval(31), kmh: 24, automaticRide: true) == .none, "resume")
        for second in 32...212 {
            let event = auto.observe(time: autoTime.addingTimeInterval(Double(second)), kmh: 0, automaticRide: true)
            check(event == (second == 212 ? .finish : .none), "automatic finish threshold")
        }
        for second in 0...30 {
            check(auto.observe(time: autoTime.addingTimeInterval(Double(second)), kmh: 6, automaticRide: false) == .none, "walking not ride")
        }
        check(auto.observe(time: autoTime.addingTimeInterval(40), kmh: 30, automaticRide: false) == .none, "candidate")
        check(auto.observe(time: autoTime.addingTimeInterval(90), kmh: 30, automaticRide: false) == .none, "GPS gap resets candidate")
        let routeStart = RouteSample(time: autoTime, latitude: 2.4, longitude: -76.6, elevation: 1700, speed: 20, segment: true)
        let routeEnd = RouteSample(time: autoTime.addingTimeInterval(1), latitude: 2.401, longitude: -76.6, elevation: nil, speed: 25, segment: false)
        let encoder = JSONEncoder()
        var routeData = try! encoder.encode(routeStart); routeData.append(10)
        routeData.append(Data("invalid".utf8)); routeData.append(10)
        routeData.append(try! encoder.encode(routeEnd)); routeData.append(10)
        routeData.append(try! encoder.encode(routeStart))
        check(RouteArchive.decode(routeData) == [routeStart, routeEnd], "route recovery and duplicate rejection")
        check(near(MotoMath.signedAngle(1-359),2), "cross north right")
        check(near(MotoMath.signedAngle(359-1),-2), "cross north left")
        let head = MotoMath.wind(speed: 20, from: 0, course: 0, vehicleSpeed: 60)!
        check(near(head.head,20) && near(head.apparent,80), "headwind")
        let tail = MotoMath.wind(speed: 20, from: 180, course: 0, vehicleSpeed: 60)!
        check(near(tail.head,-20) && near(tail.apparent,40), "tailwind")
        let cross = MotoMath.wind(speed: 20, from: 90, course: 0, vehicleSpeed: 60)!
        check(near(cross.lateral,20) && near(cross.apparent,hypot(60,20)), "crosswind")
        let left = MotoMath.wind(speed: 20, from: 270, course: 0, vehicleSpeed: 60)!
        check(near(left.lateral,-20), "wind from left")
        check(MotoMath.wind(speed: -1, from: 0, course: 0, vehicleSpeed: 50) == nil, "invalid wind")
        check(MotoMath.wind(speed: 0, from: 0, course: 0, vehicleSpeed: 60)?.apparent == 60, "calm")
        check(MotoMath.estimatedLean(speed: 12, previousCourse: 355, course: 5, dt: 2, courseAccuracy: 2, speedAccuracy: 1, previousSpeed: 12)! > 0, "right lean")
        check(MotoMath.estimatedLean(speed: 12, previousCourse: 5, course: 355, dt: 2, courseAccuracy: 2, speedAccuracy: 1, previousSpeed: 12)! < 0, "left lean")
        check(MotoMath.estimatedLean(speed: 12, previousCourse: 0, course: 2, dt: 2, courseAccuracy: 5, speedAccuracy: 1, previousSpeed: 12) == nil, "unresolved turn")
        check(MotoMath.estimatedLean(speed: 2, previousCourse: 0, course: 15, dt: 1, courseAccuracy: 2, speedAccuracy: 1, previousSpeed: 2) == nil, "low speed")
        check(MotoMath.estimatedLean(speed: 12, previousCourse: 0, course: 15, dt: 10, courseAccuracy: 2, speedAccuracy: 1, previousSpeed: 12) == nil, "GPS gap")
        check(MotoMath.normalizedRotation(270) == 270 && MotoMath.normalizedRotation(45) == 0, "rotation")
        let date = Date(timeIntervalSince1970: 1000)
        check(MotoMath.fresh(date, now: date.addingTimeInterval(5), limit: 10), "fresh")
        check(!MotoMath.fresh(date, now: date.addingTimeInterval(11), limit: 10), "stale")
        let historical = """
        {"id":"779B96F2-D9D0-42F5-BB3D-60EFEEA5D628","date":0,"duration":60,"distance":100,"maxSpeed":15}
        """
        let old = try! JSONDecoder().decode(TripSummary.self, from: Data(historical.utf8))
        check(old.ascent == nil && near(old.averageSpeed!, 6), "historical data compatibility")
        check(MotoMath.nightHour(23, start: 18, end: 6), "night before midnight")
        check(MotoMath.nightHour(2, start: 18, end: 6), "night after midnight")
        check(!MotoMath.nightHour(6, start: 18, end: 6), "night end exclusive")
        check(!MotoMath.nightHour(12, start: 18, end: 6), "day")
        check(MotoMath.nightHour(9, start: 8, end: 11), "schedule without midnight")
        check(MotoMath.nightHour(12, start: 8, end: 8), "all-day night")
        check(!MotoMath.nightHour(25, start: 18, end: 6), "invalid hour")
        let issuedAt = Date(timeIntervalSince1970: 2000)
        let request = ShortcutRequest(command: .explorer, issuedAt: issuedAt)
        check(request.isFresh(now: issuedAt.addingTimeInterval(119)), "fresh shortcut")
        check(!request.isFresh(now: issuedAt.addingTimeInterval(121)), "stale shortcut")
        check(!request.isFresh(now: issuedAt.addingTimeInterval(-10)), "invalid future request")
        let encoded = try! JSONEncoder().encode(request)
        check(try! JSONDecoder().decode(ShortcutRequest.self, from: encoded).command == .explorer, "shortcut coding")
        for command in [ShortcutCommand.home, .moto, .explorer, .log, .environment] {
            check(ShortcutDecision.resolve(command, recording: false, moving: false).destination == command.rawValue, "route")
            check(ShortcutDecision.resolve(command, recording: true, moving: false).destination == "moto", "active trip protected")
            check(ShortcutDecision.resolve(command, recording: false, moving: true).destination == nil, "moving navigation lock")
        }
        for command in [ShortcutCommand.night, .day] {
            let decision = ShortcutDecision.resolve(command, recording: true, moving: true)
            check(decision.destination == nil && decision.appearance == command.rawValue, "passive appearance only")
        }
        let goodSpeed = RideSpeed.direct(speed: 20, speedAccuracy: 1, horizontalAccuracy: 25)!
        check(near(goodSpeed.kmh, 72) && !goodSpeed.approximate, "good GPS velocity")
        let weakSpeed = RideSpeed.direct(speed: 20, speedAccuracy: 4, horizontalAccuracy: 60)!
        check(weakSpeed.approximate, "approximate GPS velocity")
        check(RideSpeed.direct(speed: -1, speedAccuracy: 1, horizontalAccuracy: 20) == nil, "invalid speed")
        check(RideSpeed.direct(speed: 20, speedAccuracy: -1, horizontalAccuracy: 20) == nil, "invalid accuracy")
        check(RideSpeed.displacement(meters: 40, seconds: 4, firstAccuracy: 6, lastAccuracy: 6)?.approximate == true, "position estimate")
        check(RideSpeed.displacement(meters: 5, seconds: 4, firstAccuracy: 10, lastAccuracy: 10) == nil, "stationary uncertainty")
        var ride = RideTelemetry()
        ride.record(time: issuedAt, speed: 10, lean: -10)
        ride.record(time: issuedAt.addingTimeInterval(2), speed: 30, lean: 20)
        check(near(ride.averageSpeed!, 20) && near(ride.averageLean!, 15), "weighted averages")
        ride.record(time: issuedAt.addingTimeInterval(30), speed: 60, lean: nil)
        check(ride.speedSeconds == 2 && ride.leanSeconds == 2, "no interpolation across GPS gap")
        ride.breakContinuity()
        ride.record(time: issuedAt.addingTimeInterval(31), speed: 60, lean: nil)
        check(ride.speedSeconds == 2, "no interpolation across interruption")
        let trip = TripSummary(id: UUID(), date: issuedAt, duration: 60, distance: 100, maxSpeed: 30, telemetry: ride, wallDuration: 60)
        check(near(trip.speedCoverage!, 2.0/60) && near(trip.averageLean!, 15), "coverage and summary")
        let roundtrip = try! JSONDecoder().decode(TripSummary.self, from: JSONEncoder().encode(trip))
        check(roundtrip == trip, "roundtrip statistics")
        var turn = MotoMath.TurnEstimator()
        var lean: Double?
        for i in 0..<6 {
            lean = turn.update(.init(time: issuedAt.addingTimeInterval(Double(i)), speed: 12,
                                    course: Double((350 + 5 * i) % 360), courseAccuracy: 12, speedAccuracy: 2))
        }
        check((lean ?? 0) > 0, "multi-fix right turn crossing north")
        lean = turn.update(.init(time: issuedAt.addingTimeInterval(30), speed: 12, course: 30, courseAccuracy: 8, speedAccuracy: 2))
        check(lean == nil, "turn reset after gap")
        turn.reset()
        for i in 0..<6 {
            lean = turn.update(.init(time: issuedAt.addingTimeInterval(Double(i)), speed: 12,
                                    course: Double(40 - 5 * i), courseAccuracy: 12, speedAccuracy: 2))
        }
        check((lean ?? 0) < 0, "multi-fix left turn")
        turn.reset()
        for i in 0..<6 {
            lean = turn.update(.init(time: issuedAt.addingTimeInterval(Double(i)), speed: 12,
                                    course: Double(40 + i % 2), courseAccuracy: 12, speedAccuracy: 2))
        }
        check(lean == nil, "straight heading uncertainty")
        var liveLean = MotoMath.LiveLean()
        let first = MotoMath.TurnSample(time: issuedAt, speed: 12, course: 350, courseAccuracy: 2, speedAccuracy: 1)
        let second = MotoMath.TurnSample(time: issuedAt.addingTimeInterval(1), speed: 12, course: 0, courseAccuracy: 2, speedAccuracy: 1)
        liveLean.update(first, horizontalAccuracy: 10, confirmed: nil, now: first.time)
        liveLean.update(second, horizontalAccuracy: 10, confirmed: nil, now: second.time)
        check((liveLean.value ?? 0) > 0 && !liveLean.isRecent, "fast live right turn")
        let straight = MotoMath.TurnSample(time: issuedAt.addingTimeInterval(2), speed: 12, course: 0, courseAccuracy: 2, speedAccuracy: 1)
        liveLean.update(straight, horizontalAccuracy: 10, confirmed: nil, now: straight.time)
        check(liveLean.value != nil && liveLean.isRecent, "last turn explicitly recent")
        liveLean.expire(now: issuedAt.addingTimeInterval(6))
        check(liveLean.value == nil && !liveLean.isRecent, "expired lean not displayed")
        liveLean.update(first, horizontalAccuracy: 10, confirmed: 20, now: issuedAt.addingTimeInterval(12))
        check(liveLean.value == nil, "historic batch not displayed")
        liveLean.update(second, horizontalAccuracy: 10, confirmed: 20, now: second.time)
        liveLean.update(straight, horizontalAccuracy: 60, confirmed: 20, now: straight.time)
        check(liveLean.value == nil, "poor GPS clears live lean")
        liveLean.reset()
        for i in 0..<3 {
            let mid = MotoMath.TurnSample(time:issuedAt.addingTimeInterval(Double(i)), speed:12, course:Double(30+i*6), courseAccuracy:7, speedAccuracy:1)
            liveLean.update(mid,horizontalAccuracy:10,confirmed:nil,now:mid.time)
        }
        check((liveLean.value ?? 0) > 0 && !liveLean.isRecent, "short consistent live turn")
        check(ride.maxLean == 20, "maximum absolute lean")
        var deletion = TripDeletion()
        deletion.local([trip.id.uuidString])
        check(!deletion.permits(trip.id) && deletion.pending.contains(trip.id.uuidString), "local tombstone")
        var peer = TripDeletion()
        peer.remote(Array(deletion.pending))
        check(!peer.permits(trip.id) && peer.pending.isEmpty, "remote tombstone prevents resurrection")
        deletion.acknowledge([trip.id.uuidString])
        let restored = TripDeletion(deleted: Array(deletion.deleted), pending: Array(deletion.pending))
        check(!restored.permits(trip.id) && restored.pending.isEmpty, "persistent acknowledged deletion")
        for command in [ShortcutCommand.home, .moto, .explorer, .log, .environment] {
            check(ShortcutCommand.fromWidgetURL(command.widgetURL) == command, "widget route roundtrip")
        }
        for invalid in ["https://moto", "chronos-module://night", "chronos-module://unknown",
                        "chronos-module://moto?start=true", "chronos-module://log/extra",
                        "chronos-module://user@moto", "chronos-module://moto#start"] {
            check(ShortcutCommand.fromWidgetURL(URL(string: invalid)!) == nil, "reject invalid widget route")
        }
        let initialTotals = RideTotals.from([trip, trip])
        check(initialTotals.count == 1 && near(initialTotals.meters, trip.distance), "odometer migration deduplicates trips")
        let history = RideHistory(trips: [], totals: initialTotals)
        let encodedHistory = try! JSONEncoder().encode(history)
        let decodedHistory = try! JSONDecoder().decode(RideHistory.self, from: encodedHistory)
        check(decodedHistory.trips.isEmpty && decodedHistory.totals == initialTotals, "odometer survives deletion and reload")
        let batchNow = Date()
        let segment = batchNow.addingTimeInterval(-120)
        check(MotoMath.acceptsRideFix(batchNow.addingTimeInterval(-30), now: batchNow, segmentStart: segment), "delayed batch belongs to active segment")
        check(!MotoMath.acceptsRideFix(batchNow.addingTimeInterval(-130), now: batchNow, segmentStart: segment), "discard fixes before active segment")
        check(!MotoMath.acceptsRideFix(batchNow.addingTimeInterval(-301), now: batchNow, segmentStart: batchNow.addingTimeInterval(-600)), "discard excessive backlog")
        check(!MotoMath.acceptsRideFix(batchNow.addingTimeInterval(5), now: batchNow, segmentStart: segment), "discard future GPS")
        check(!MotoMath.acceptsRideFix(batchNow, now: batchNow, segmentStart: nil), "no historical fixes without active segment")
        check(MotoMath.distanceDecision(observationGap: 1, anchorAge: 20, step: 8, previousAccuracy: 8, accuracy: 8, speed: 1) == .add, "slow motion with continuous fixes")
        check(MotoMath.distanceDecision(observationGap: 20, anchorAge: 20, step: 100, previousAccuracy: 8, accuracy: 8, speed: 10) == .reset, "never bridge GPS gaps")
        check(MotoMath.distanceDecision(observationGap: 1, anchorAge: 1, step: 8, previousAccuracy: 8, accuracy: 8, speed: 0) == .reset, "stationary drift rejected")
        check(MotoMath.distanceDecision(observationGap: 1, anchorAge: 1, step: 3, previousAccuracy: 8, accuracy: 8, speed: 1) == .hold, "hold uncertain short step")
        print("Telemetry, deletion, odometer, GPS batch quality, shortcut and widget routing tests passed")
    }
}

