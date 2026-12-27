import Foundation

struct TripSummary: Codable, Identifiable, Equatable {
    let id: UUID
    let date: Date
    let duration: TimeInterval
    let distance: Double
    let maxSpeed: Double?
    var ascent: Double? = nil
    var averageSpeed: Double? { duration > 0 ? distance / duration * 3.6 : nil }
}

func metric(_ value: Double?, decimals: Int = 0) -> String {
    guard let value, value.isFinite else { return "—" }
    return String(format: "%.*f", decimals, value)
}

func clockDuration(_ value: TimeInterval) -> String {
    let n = max(0, Int(value))
    return String(format: "%02d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60)
}
