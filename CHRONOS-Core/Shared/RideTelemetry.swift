import Foundation

struct RideSpeed {
    let kmh: Double
    let uncertainty: Double?
    let approximate: Bool

    // Speed uncertainty is separately measured by Core Location, not horizontal accuracy.
    static func direct(speed: Double, speedAccuracy: Double, horizontalAccuracy: Double) -> RideSpeed? {
        guard [speed, speedAccuracy, horizontalAccuracy].allSatisfy({ $0.isFinite }),
              (0...80).contains(speed), (0...6).contains(speedAccuracy), (0...100).contains(horizontalAccuracy) else { return nil }
        return RideSpeed(kmh: speed * 3.6, uncertainty: speedAccuracy * 3.6,
                         approximate: speedAccuracy > 3 || horizontalAccuracy > 35)
    }

    static func displacement(meters: Double, seconds: Double, firstAccuracy: Double, lastAccuracy: Double) -> RideSpeed? {
        guard [meters, seconds, firstAccuracy, lastAccuracy].allSatisfy({ $0.isFinite }),
              (2...12).contains(seconds), (0...35).contains(firstAccuracy), (0...35).contains(lastAccuracy),
              meters > firstAccuracy + lastAccuracy, meters / seconds <= 80,
              (firstAccuracy + lastAccuracy) / seconds <= 6 else { return nil }
        return RideSpeed(kmh: meters / seconds * 3.6,
                         uncertainty: (firstAccuracy + lastAccuracy) / seconds * 3.6, approximate: true)
    }
}

struct RideTelemetry: Codable, Equatable {
    private(set) var speedSeconds: Double = 0
    private(set) var speedIntegral: Double = 0
    private(set) var leanSeconds: Double = 0
    private(set) var leanIntegral: Double = 0
    private(set) var speedSamples: Int = 0
    private(set) var leanSamples: Int = 0
    private(set) var maxLean: Double? = nil
    private(set) var movingSeconds: Double? = nil
    private(set) var stationarySeconds: Double? = nil
    private var lastTime: Date?
    private var lastSpeed: Double?
    private var lastLean: Double?
    var averageSpeed: Double? { speedSeconds > 0 ? speedIntegral / speedSeconds : nil }
    var averageLean: Double? { leanSeconds > 0 ? leanIntegral / leanSeconds : nil }

    mutating func record(time: Date, speed: Double?, lean: Double?) {
        if let lastTime, time <= lastTime { return }
        let speed = speed.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let lean = lean.flatMap { $0.isFinite && abs($0) <= 60 ? abs($0) : nil }
        if let lastTime {
            let dt = time.timeIntervalSince(lastTime)
            if dt > 0 && dt <= 10 {
                if let previous = lastSpeed, let speed {
                    speedIntegral += (previous + speed) * 0.5 * dt; speedSeconds += dt
                    if previous >= 3 && speed >= 3 { movingSeconds = (movingSeconds ?? 0) + dt }
                    else if previous < 3 && speed < 3 { stationarySeconds = (stationarySeconds ?? 0) + dt }
                }
                if let previous = lastLean, let lean {
                    leanIntegral += (previous + lean) * 0.5 * dt; leanSeconds += dt
                }
            }
        }
        if speed != nil { speedSamples += 1 }
        if let lean { leanSamples += 1; maxLean = max(maxLean ?? 0, lean) }
        lastTime = time; lastSpeed = speed; lastLean = lean
    }

    mutating func breakContinuity() {
        lastTime = nil; lastSpeed = nil; lastLean = nil
    }
}

