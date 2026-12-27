import Foundation

enum MotoMath {
    static let gravity = 9.80665

    static func signedAngle(_ value: Double) -> Double {
        guard value.isFinite else { return .nan }
        let wrapped = value.truncatingRemainder(dividingBy: 360)
        return wrapped > 180 ? wrapped - 360 : wrapped < -180 ? wrapped + 360 : wrapped
    }

    // Positive = right turn. Approximation for coordinated steady turns only.
    static func estimatedLean(speed: Double, previousCourse: Double, course: Double,
                              dt: Double, courseAccuracy: Double, speedAccuracy: Double,
                              previousSpeed: Double) -> Double? {
        guard [speed, previousSpeed, previousCourse, course, dt, courseAccuracy, speedAccuracy].allSatisfy({ $0.isFinite }),
              speed >= 5, previousSpeed >= 5, (0.5...3).contains(dt),
              (0...8).contains(courseAccuracy), (0...2).contains(speedAccuracy),
              (0..<360).contains(course), (0..<360).contains(previousCourse),
              abs(speed - previousSpeed) / dt <= 2 else { return nil }
        let rate = signedAngle(course - previousCourse) / dt
        guard abs(rate) <= 45 else { return nil }
        // Heading change smaller than the reported uncertainty cannot resolve a turn.
        guard abs(rate * dt) >= max(3, courseAccuracy * 2) else { return nil }
        let degrees = atan(speed * rate * .pi / 180 / gravity) * 180 / .pi
        return abs(degrees) <= 60 ? degrees : nil
    }

    struct Wind: Equatable {
        let head: Double // positive headwind; negative tailwind
        let lateral: Double // positive from right
        let apparent: Double
    }

    // Meteorological direction is where the wind comes FROM, true north.
    static func wind(speed: Double, from: Double, course: Double, vehicleSpeed: Double) -> Wind? {
        guard [speed, from, course, vehicleSpeed].allSatisfy({ $0.isFinite }),
              speed >= 0, vehicleSpeed >= 0, (0...360).contains(from),
              (0..<360).contains(course) else { return nil }
        let angle = signedAngle(from - course) * .pi / 180
        let head = speed * cos(angle)
        let lateral = speed * sin(angle)
        return Wind(head: head, lateral: lateral, apparent: hypot(vehicleSpeed + head, lateral))
    }

    static func fresh(_ date: Date, now: Date = Date(), limit: TimeInterval) -> Bool {
        let age = now.timeIntervalSince(date)
        return age >= -2 && age <= limit
    }

    // Local scheduled appearance; same hour means all-day night.
    static func nightHour(_ hour: Int, start: Int, end: Int) -> Bool {
        guard (0..<24).contains(hour), (0..<24).contains(start), (0..<24).contains(end) else { return false }
        if start == end { return true }
        if start < end { return hour >= start && hour < end }
        return hour >= start || hour < end
    }

    static func normalizedRotation(_ degrees: Int) -> Int {
        [0, 90, 180, 270].contains(degrees) ? degrees : 0
    }
}
