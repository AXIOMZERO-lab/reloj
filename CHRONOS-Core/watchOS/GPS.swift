import Foundation
import Combine
import CoreLocation
import CoreMotion

struct Waypoint: Codable {
    let latitude: Double
    let longitude: Double
    let date: Date
    var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
}

final class GPS: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var speed: Double?
    @Published private(set) var speedSource = "Sin lectura"
    @Published private(set) var backgroundEnabled = false
    @Published private(set) var telemetry = RideTelemetry()
    @Published private(set) var accuracy: Double?
    @Published private(set) var position: CLLocation?
    @Published private(set) var heading: Double?
    @Published private(set) var headingIsTrue = false
    @Published private(set) var course: Double?
    @Published private(set) var lean: Double?
    @Published private(set) var speedAccuracy: Double?
    @Published private(set) var sessionPaused = false
    @Published private(set) var ascent: Double = 0
    @Published private(set) var altitude: Double?
    var altitudeSource: String { altitude == nil ? "Sin lectura" : absoluteAltitudeSeen ? "Altitud absoluta" : "Altitud GPS" }
    @Published private(set) var pressure: Double?
    @Published private(set) var permission = "Sin comprobar"
    @Published private(set) var recording = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var distance: Double = 0
    @Published private(set) var maxSpeed: Double?
    @Published private(set) var waypoint: Waypoint?
    private let manager = CLLocationManager()
    private let altimeter = CMAltimeter()
    private var active = false
    private var foreground = false
    private var lastSpeedAt: Date?
    private var speedAnchor: CLLocation?
    private var lastProcessedFix: Date?
    private var lastSample: Date?
    private var lastHeading: Date?
    private var lastAltitude: Date?
    private var lastPressure: Date?
    private var absoluteAltitudeSeen = false
    private var sensorGeneration = 0
    private var timer: Timer?
    private var tripDate: Date?
    private var segmentStart: Date?
    private var accumulated: TimeInterval = 0
    private var anchor: CLLocation?
    private var previousMotionFix: CLLocation?
    private var altitudeAnchor: Double?
    private var currentID: UUID?
    private var lastCheckpoint = Date.distantPast
    private let checkpointKey = "chronos.activeTrip.v1"
    private struct Checkpoint: Codable {
        let id: UUID
        let date: Date
        let elapsed: TimeInterval
        let distance: Double
        let maxSpeed: Double?
        let ascent: Double
        let completed: Bool
        var telemetry: RideTelemetry? = nil
        var wallDuration: Double? = nil
    }
    private(set) var pendingTrip: TripSummary?
    private let waypointKey = "chronos.waypoint.v1"

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: waypointKey) {
            waypoint = try? JSONDecoder().decode(Waypoint.self, from: data)
        }
        restoreCheckpoint()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        syncPermission()
    }

    var quality: String {
        guard let accuracy else { return permission == "GPS autorizado" ? "Buscando GPS" : permission }
        if accuracy > 35 { return "GPS débil" }
        return "GPS ±\(Int(accuracy.rounded())) m"
    }
    var goodSignal: Bool { (accuracy ?? .infinity) <= 35 }
    var direction: Double? { heading ?? course }
    var directionLabel: String { heading != nil ? (headingIsTrue ? "Norte verdadero" : "Norte magnético") : course != nil ? "Rumbo GPS" : "Sin rumbo" }
    var directionIsTrue: Bool { heading == nil ? course != nil : headingIsTrue }
    var waypointDistance: Double? {
        guard let position, let waypoint else { return nil }
        return position.distance(from: waypoint.location)
    }
    var waypointBearing: Double? {
        guard let position, let waypoint else { return nil }
        let a = position.coordinate.latitude * .pi / 180
        let b = waypoint.latitude * .pi / 180
        let d = (waypoint.longitude - position.coordinate.longitude) * .pi / 180
        let y = sin(d) * cos(b)
        let x = cos(a) * sin(b) - sin(a) * cos(b) * cos(d)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    func begin() {
        guard !foreground else { return }
        foreground = true
        active = true
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        syncPermission()
        startAltitude()
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.tick()
            }
        }
        tick()
    }

    func end() {
        guard foreground || active else { return }
        foreground = false
        manager.stopUpdatingHeading()
        sensorGeneration += 1
        altimeter.stopRelativeAltitudeUpdates()
        altimeter.stopAbsoluteAltitudeUpdates()
        heading = nil; pressure = nil; lastHeading = nil; lastPressure = nil
        absoluteAltitudeSeen = false
        if recording && backgroundEnabled {
            tick()
            checkpoint()
            return // A user-started trip keeps Core Location running in background.
        }
        pauseSegment()
        if recording { sessionPaused = true; checkpoint() }
        active = false
        configureBackground(false)
        manager.stopUpdatingLocation()
        timer?.invalidate()
        timer = nil
        clearLocation()
        altitude = nil; lastAltitude = nil
    }

    private func configureBackground(_ requested: Bool) {
        let supported = (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true
        let authorized = manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
        let enabled = requested && supported && authorized
        if enabled != backgroundEnabled {
            manager.allowsBackgroundLocationUpdates = enabled
            backgroundEnabled = enabled
        }
    }

    func startTrip() {
        guard !recording else { return }
        recording = true
        tripDate = Date()
        currentID = UUID()
        sessionPaused = !active
        elapsed = 0
        accumulated = 0
        distance = 0
        maxSpeed = nil
        telemetry = RideTelemetry()
        ascent = 0
        altitudeAnchor = nil
        anchor = nil
        if active { syncPermission() }
        checkpoint()
    }

    func finishTrip() -> TripSummary? {
        guard recording, let tripDate, let currentID else { return nil }
        pauseSegment()
        let trip = TripSummary(id: currentID, date: tripDate, duration: elapsed, distance: distance, maxSpeed: maxSpeed, ascent: ascent,
                               telemetry: telemetry, wallDuration: max(0, Date().timeIntervalSince(tripDate)))
        pendingTrip = trip
        checkpoint(completed: true)
        recording = false
        configureBackground(false)
        sessionPaused = false
        return trip
    }

    func acknowledgeTrip(_ id: UUID) {
        guard pendingTrip?.id == id else { return }
        pendingTrip = nil
        UserDefaults.standard.removeObject(forKey: checkpointKey)
    }

    private func checkpoint(completed: Bool = false) {
        guard let currentID, let tripDate else { return }
        let snapshot = Checkpoint(id: currentID, date: tripDate, elapsed: elapsed, distance: distance,
                                  maxSpeed: maxSpeed, ascent: ascent, completed: completed,
                                  telemetry: telemetry, wallDuration: max(0, Date().timeIntervalSince(tripDate)))
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: checkpointKey)
            lastCheckpoint = Date()
        }
    }

    private func restoreCheckpoint() {
        guard let data = UserDefaults.standard.data(forKey: checkpointKey),
              let value = try? JSONDecoder().decode(Checkpoint.self, from: data) else { return }
        if value.completed {
            pendingTrip = TripSummary(id: value.id, date: value.date, duration: value.elapsed,
                                      distance: value.distance, maxSpeed: value.maxSpeed, ascent: value.ascent,
                                      telemetry: value.telemetry, wallDuration: value.wallDuration)
        } else {
            currentID = value.id; tripDate = value.date
            elapsed = value.elapsed; accumulated = value.elapsed; distance = value.distance
            maxSpeed = value.maxSpeed; ascent = value.ascent
            telemetry = value.telemetry ?? RideTelemetry(); telemetry.breakContinuity()
            recording = true; sessionPaused = true
        }
    }

    func markWaypoint() -> Bool {
        guard let position, position.horizontalAccuracy <= 50 else { return false }
        let mark = Waypoint(latitude: position.coordinate.latitude,
                            longitude: position.coordinate.longitude, date: Date())
        waypoint = mark
        if let data = try? JSONEncoder().encode(mark) {
            UserDefaults.standard.set(data, forKey: waypointKey)
        }
        return true
    }

    func clearWaypoint() {
        waypoint = nil
        UserDefaults.standard.removeObject(forKey: waypointKey)
    }

    private func pauseSegment() {
        if let segmentStart { accumulated += max(0, Date().timeIntervalSince(segmentStart)) }
        segmentStart = nil
        telemetry.breakContinuity()
        elapsed = accumulated
        anchor = nil
        altitudeAnchor = nil
    }

    private func tick() {
        if let segmentStart { elapsed = accumulated + max(0, Date().timeIntervalSince(segmentStart)) }
        if recording && Date().timeIntervalSince(lastCheckpoint) >= 5 { checkpoint() }
        if let lastSpeedAt {
            if !MotoMath.fresh(lastSpeedAt, limit: 8) { speed = nil; speedAccuracy = nil; speedSource = "Sin velocidad"; self.lastSpeedAt = nil }
            else if Date().timeIntervalSince(lastSpeedAt) > 3 { speedSource = "Última lectura" }
        }
        if let lastSample, !MotoMath.fresh(lastSample, limit: 12) { clearLocation() }
        if let lastHeading, Date().timeIntervalSince(lastHeading) > 5 { heading = nil }
        if let lastAltitude, Date().timeIntervalSince(lastAltitude) > 10 { altitude = nil; absoluteAltitudeSeen = false }
        if let lastPressure, Date().timeIntervalSince(lastPressure) > 10 { pressure = nil }
    }

    private func clearLocation() {
        speed = nil
        speedSource = "Sin lectura"
        lastSpeedAt = nil
        speedAnchor = nil
        accuracy = nil
        position = nil
        course = nil
        lean = nil
        speedAccuracy = nil
        previousMotionFix = nil
        lastSample = nil
        anchor = nil
        altitudeAnchor = nil
        telemetry.breakContinuity()
    }

    private func startAltitude() {
        sensorGeneration += 1
        let generation = sensorGeneration
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let self, self.foreground, self.sensorGeneration == generation, let data else { return }
                self.pressure = data.pressure.doubleValue * 10
                self.lastPressure = Date()
            }
        }
        if CMAltimeter.isAbsoluteAltitudeAvailable() {
            altimeter.startAbsoluteAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let self, self.foreground, self.sensorGeneration == generation, let data else { return }
                self.altitude = data.altitude
                self.absoluteAltitudeSeen = true
                self.lastAltitude = Date()
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { syncPermission() }

    private func syncPermission() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            permission = manager.accuracyAuthorization == .fullAccuracy ? "GPS autorizado" : "GPS aproximado"
            if active {
                if foreground { configureBackground(recording) }
                manager.startUpdatingLocation()
                if recording && segmentStart == nil { segmentStart = Date(); sessionPaused = false }
                if foreground && CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
            }
        case .notDetermined:
            permission = "Permiso pendiente"
        case .denied, .restricted:
            permission = "GPS sin permiso"
            configureBackground(false)
            if recording { pauseSegment(); sessionPaused = true; checkpoint() }
            manager.stopUpdatingLocation()
            manager.stopUpdatingHeading()
            clearLocation()
            heading = nil
        @unknown default:
            permission = "Permiso desconocido"
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard foreground, newHeading.headingAccuracy >= 0 else { return }
        headingIsTrue = newHeading.trueHeading >= 0
        heading = headingIsTrue ? newHeading.trueHeading : newHeading.magneticHeading
        lastHeading = Date()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard active else { return }
        for fix in locations.sorted(by: { $0.timestamp < $1.timestamp }) { handleFix(fix) }
    }

    private func handleFix(_ fix: CLLocation) {
        guard fix.horizontalAccuracy >= 0, fix.horizontalAccuracy.isFinite,
              CLLocationCoordinate2DIsValid(fix.coordinate),
              MotoMath.fresh(fix.timestamp, limit: 12),
              lastProcessedFix.map({ fix.timestamp > $0 }) ?? true else { return }
        lastProcessedFix = fix.timestamp
        lastSample = fix.timestamp
        accuracy = fix.horizontalAccuracy
        position = fix
        let direct = RideSpeed.direct(speed: fix.speed, speedAccuracy: fix.speedAccuracy, horizontalAccuracy: fix.horizontalAccuracy)
        var fallback: RideSpeed?
        if let previous = speedAnchor {
            let dt = fix.timestamp.timeIntervalSince(previous.timestamp)
            if dt >= 2 {
                fallback = RideSpeed.displacement(meters: fix.distance(from: previous), seconds: dt,
                                                  firstAccuracy: previous.horizontalAccuracy, lastAccuracy: fix.horizontalAccuracy)
                speedAnchor = fix
            }
        } else { speedAnchor = fix }
        if let reading = direct ?? fallback {
            speed = reading.kmh
            speedAccuracy = reading.uncertainty
            speedSource = direct == nil ? "Por distancia" : reading.approximate ? "GPS aprox." : "GPS"
            lastSpeedAt = fix.timestamp
        } else if let lastSpeedAt, MotoMath.fresh(lastSpeedAt, limit: 8), speed != nil {
            speedSource = "Última lectura"
        } else {
            speed = nil; speedAccuracy = nil; speedSource = "Sin velocidad"
        }
        course = fix.horizontalAccuracy <= 35 && (0..<360).contains(fix.course) && (0...15).contains(fix.courseAccuracy) ? fix.course : nil
        let reliable = direct.map { !$0.approximate } ?? false
        if let old = previousMotionFix, let course, reliable {
            lean = MotoMath.estimatedLean(speed: fix.speed, previousCourse: old.course, course: course,
                dt: fix.timestamp.timeIntervalSince(old.timestamp),
                courseAccuracy: (old.courseAccuracy >= 0 ? max(old.courseAccuracy, fix.courseAccuracy) : -1),
                speedAccuracy: max(old.speedAccuracy, fix.speedAccuracy), previousSpeed: old.speed)
        } else { lean = nil }
        previousMotionFix = course != nil && reliable ? fix : nil
        if !absoluteAltitudeSeen, (0...50).contains(fix.verticalAccuracy), fix.altitude.isFinite { altitude = fix.altitude; lastAltitude = Date() }

        guard recording, segmentStart != nil, let tripDate, fix.timestamp >= tripDate else { return }
        // Only direct GPS readings enter the average and maximum; cached/displacement readings are display-only.
        telemetry.record(time: fix.timestamp, speed: direct?.kmh, lean: lean)
        if let direct, !direct.approximate { maxSpeed = max(maxSpeed ?? 0, direct.kmh) }
        if fix.horizontalAccuracy <= 35 {
            if (0...15).contains(fix.verticalAccuracy), fix.altitude.isFinite {
                if let previous = altitudeAnchor {
                    let change = fix.altitude - previous
                    if abs(change) >= max(5, fix.verticalAccuracy) {
                        if change > 0 { ascent += change }; altitudeAnchor = fix.altitude
                    }
                } else { altitudeAnchor = fix.altitude }
            } else { altitudeAnchor = nil }
            if let old = anchor {
                let delta = fix.timestamp.timeIntervalSince(old.timestamp)
                let step = fix.distance(from: old)
                let minimum = max(5, min(20, max(old.horizontalAccuracy, fix.horizontalAccuracy) * 0.5))
                if delta > 15 || delta <= 0 || step / delta > 80 {
                    anchor = fix
                } else if step >= minimum && (fix.speed < 0 || fix.speed > 0.5) {
                    distance += step
                    anchor = fix
                }
            } else { anchor = fix }
        } else { anchor = nil; altitudeAnchor = nil }
        // Location callbacks also checkpoint in background, even if the UI timer is suspended.
        tick()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .denied { clearLocation(); syncPermission() }
        else { tick() }
    }
}
