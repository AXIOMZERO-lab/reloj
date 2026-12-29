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

    // GPS-only steady-turn estimate; a wrist-mounted IMU cannot measure motorcycle roll.
    struct TurnSample {
        let time: Date
        let speed: Double // m/s
        let course: Double
        let courseAccuracy: Double
        let speedAccuracy: Double
    }

    struct TurnEstimator {
        private var samples: [TurnSample] = []
        mutating func reset() { samples.removeAll() }

        mutating func update(_ sample: TurnSample) -> Double? {
            guard [sample.speed, sample.course, sample.courseAccuracy, sample.speedAccuracy].allSatisfy({ $0.isFinite }),
                  (3...80).contains(sample.speed), (0..<360).contains(sample.course),
                  (0...20).contains(sample.courseAccuracy), (0...4).contains(sample.speedAccuracy) else {
                reset(); return nil
            }
            if let last = samples.last {
                let dt = sample.time.timeIntervalSince(last.time)
                if dt <= 0 { return nil }
                if dt > 3.5 || abs(sample.speed - last.speed) / dt > 3 { reset() }
            }
            samples.append(sample)
            samples.removeAll { sample.time.timeIntervalSince($0.time) > 6 }
            guard samples.count >= 3, let first = samples.first else { return nil }
            let duration = sample.time.timeIntervalSince(first.time)
            guard duration >= 2 else { return nil }
            var angles = [0.0]
            for index in 1..<samples.count {
                let delta = MotoMath.signedAngle(samples[index].course - samples[index - 1].course)
                let dt = samples[index].time.timeIntervalSince(samples[index - 1].time)
                guard abs(delta / dt) <= 50 else { reset(); return nil }
                angles.append(angles[index - 1] + delta)
            }
            let times = samples.map { $0.time.timeIntervalSince(first.time) }
            let count = Double(samples.count)
            let meanTime = times.reduce(0, +) / count
            let meanAngle = angles.reduce(0, +) / count
            let denominator = times.reduce(0) { $0 + pow($1 - meanTime, 2) }
            guard denominator > 0 else { return nil }
            var numerator = 0.0
            for i in times.indices { numerator += (times[i] - meanTime) * (angles[i] - meanAngle) }
            let rate = numerator / denominator
            let accuracy = samples.map(\.courseAccuracy).reduce(0, +) / count
            let total = angles.last ?? 0
            guard abs(total) >= max(5, 1.25 * accuracy), abs(rate) >= 0.8, abs(rate) <= 45,
                  rate * total > 0 else { return nil }
            // Reject oscillating headings and curves no longer consistent with the latest observation.
            let residual = zip(times, angles).map { abs($0.1 - (meanAngle + rate * ($0.0 - meanTime))) }.max() ?? 0
            let lastDelta = angles[angles.count - 1] - angles[angles.count - 2]
            guard residual <= max(5, accuracy), lastDelta * rate > 0 else { return nil }
            let averageSpeed = samples.map(\.speed).reduce(0, +) / count
            let estimate = atan(averageSpeed * rate * .pi / 180 / MotoMath.gravity) * 180 / .pi
            return abs(estimate) <= 60 ? estimate : nil
        }
    }


    // A fast, conservative display estimate independent of the trip statistics.
    // The previous sample's uncertainty also contributes to the acceptance gate.
    struct LiveLean {
        private var previous: TurnSample?
        private var recent: [TurnSample] = []
        private(set) var value: Double?
        private(set) var timestamp: Date?
        private(set) var isRecent = false

        mutating func reset() {
            previous = nil; recent.removeAll(); value = nil; timestamp = nil; isRecent = false
        }

        mutating func expire(now: Date) {
            if let timestamp, !MotoMath.fresh(timestamp, now: now, limit: 4) { reset() }
            else if let timestamp, now.timeIntervalSince(timestamp) > 2 { isRecent = true }
        }

        mutating func update(_ sample: TurnSample, horizontalAccuracy: Double,
                             confirmed: Double?, now: Date) {
            guard MotoMath.fresh(sample.time, now: now, limit: 3),
                  (0...35).contains(horizontalAccuracy),
                  (3...80).contains(sample.speed), (0..<360).contains(sample.course),
                  (0...20).contains(sample.courseAccuracy),
                  (0...4).contains(sample.speedAccuracy) else { reset(); return }
            let old = previous
            previous = sample
            var quick: Double?
            if let old {
                quick = MotoMath.estimatedLean(speed: sample.speed, previousCourse: old.course,
                    course: sample.course, dt: sample.time.timeIntervalSince(old.time),
                    courseAccuracy: max(old.courseAccuracy, sample.courseAccuracy),
                    speedAccuracy: max(old.speedAccuracy, sample.speedAccuracy),
                    previousSpeed: old.speed)
            }
            if let old, sample.time.timeIntervalSince(old.time) <= 0 || sample.time.timeIntervalSince(old.time) > 3.5 { recent.removeAll() }
            recent.append(sample)
            recent.removeAll { sample.time.timeIntervalSince($0.time) > 3.5 }
            // Use direction-consistent 2–3 second changes when pointwise uncertainty is too large.
            var shortEstimate: Double?
            if recent.count >= 3, let first=recent.first {
                let dt=sample.time.timeIntervalSince(first.time)
                let change=MotoMath.signedAngle(sample.course-first.course)
                let uncertainty=max(first.courseAccuracy,sample.courseAccuracy)
                let deltas=zip(recent.dropFirst(),recent).map { MotoMath.signedAngle($0.0.course-$0.1.course) }
                if dt >= 1.5, dt <= 3.5, abs(change) >= max(5,uncertainty*1.5),
                   abs(change/dt) <= 45, abs(sample.speed-first.speed)/dt <= 2,
                   deltas.allSatisfy({ abs($0) < 2 || $0*change > 0 }), let lastDelta = deltas.last, abs(lastDelta) >= 2, lastDelta*change > 0 {
                    let angle=atan(sample.speed*change/dt * .pi/180 / MotoMath.gravity)*180 / .pi
                    if abs(angle) <= 60 { shortEstimate=angle }
                }
            }
            if let estimate = confirmed ?? quick ?? shortEstimate {
                value = estimate; timestamp = sample.time
                isRecent = now.timeIntervalSince(sample.time) > 2
            } else if let timestamp, MotoMath.fresh(timestamp, now: now, limit: 4) {
                isRecent = true
            } else {
                value = nil; timestamp = nil; isRecent = false
            }
        }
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

    // A delayed batch may belong to an active ride without being a current display fix.
    static func acceptsRideFix(_ date: Date, now: Date, segmentStart: Date?) -> Bool {
        guard let segmentStart, date >= segmentStart else { return false }
        return fresh(date, now: now, limit: 300)
    }

    // Track continuity using the last observation, not the distance anchor:
    // slow travel can need several fixes to exceed the uncertainty threshold.
    enum DistanceDecision: Equatable { case reset, hold, add }
    static func distanceDecision(observationGap: Double, anchorAge: Double, step: Double,
                                 previousAccuracy: Double, accuracy: Double, speed: Double) -> DistanceDecision {
        guard [observationGap, anchorAge, step, previousAccuracy, accuracy, speed].allSatisfy({ $0.isFinite }),
              observationGap > 0, observationGap <= 15, anchorAge > 0, step >= 0,
              (0...35).contains(previousAccuracy), (0...35).contains(accuracy),
              step / anchorAge <= 80 else { return .reset }
        if speed >= 0 && speed <= 0.5 { return .reset }
        let minimum = max(5, min(20, max(previousAccuracy, accuracy) * 0.5))
        return step >= minimum ? .add : .hold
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

