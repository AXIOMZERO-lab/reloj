import Foundation

// Small aggregate only: no routes, coordinates, or duplicate trip records.
struct RideTotals: Codable, Equatable {
    private(set) var meters: Double = 0
    private(set) var count: Int = 0
    private(set) var seconds: Double = 0

    mutating func add(_ trip: TripSummary) {
        meters += trip.distance.isFinite ? max(0, trip.distance) : 0
        let elapsed = trip.wallDuration ?? trip.duration
        seconds += elapsed.isFinite ? max(0, elapsed) : 0
        count += 1
    }

    static func from(_ trips: [TripSummary]) -> Self {
        var totals = Self()
        var ids = Set<UUID>()
        for trip in trips where ids.insert(trip.id).inserted { totals.add(trip) }
        return totals
    }
}

// Store the summaries and the odometer together so replays or interruptions
// cannot increment the odometer independently of the saved trip.
struct RideHistory: Codable {
    var trips: [TripSummary]
    var totals: RideTotals
}
