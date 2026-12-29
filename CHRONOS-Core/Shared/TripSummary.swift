import Foundation

struct TripSummary: Codable, Identifiable, Equatable {
    let id: UUID
    let date: Date
    let duration: TimeInterval
    let distance: Double
    let maxSpeed: Double?
    var ascent: Double? = nil
    var telemetry: RideTelemetry? = nil
    var wallDuration: Double? = nil
    var automatic: Bool? = nil
    var routeCount: Int? = nil
    var averageSpeed: Double? {
        if let telemetry { return telemetry.averageSpeed }
        return duration > 0 ? distance / duration * 3.6 : nil
    }
    var averageLean: Double? { telemetry?.averageLean }
    var maxLean: Double? { telemetry?.maxLean }
    var leanSamples: Int? { telemetry?.leanSamples }
    var leanCoverage: Double? {
        guard let telemetry, let total = wallDuration ?? (duration > 0 ? duration : nil), total > 0 else { return nil }
        return min(1,max(0,telemetry.leanSeconds/total))
    }
    var movingSeconds: Double? { telemetry?.movingSeconds }
    var stationarySeconds: Double? { telemetry?.stationarySeconds }
    var speedCoverage: Double? {
        guard let telemetry, let total = wallDuration ?? (duration > 0 ? duration : nil), total > 0 else { return nil }
        return min(1, max(0, telemetry.speedSeconds / total))
    }
}

func metric(_ value: Double?, decimals: Int = 0) -> String {
    guard let value, value.isFinite else { return "—" }
    return String(format: "%.*f", decimals, value)
}

func clockDuration(_ value: TimeInterval) -> String {
    let n = max(0, Int(value))
    return String(format: "%02d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60)
}

