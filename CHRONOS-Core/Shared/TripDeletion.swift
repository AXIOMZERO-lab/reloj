import Foundation

// Tombstones persist independently of trips, so late or duplicated transfers cannot restore removed data.
struct TripDeletion {
    private(set) var deleted: Set<String> = []
    private(set) var pending: Set<String> = []

    init(deleted: [String] = [], pending: [String] = []) {
        self.deleted = Set(deleted)
        self.pending = Set(pending).intersection(self.deleted)
    }

    mutating func local(_ ids: [String]) {
        let valid = Set(ids.compactMap { UUID(uuidString: $0)?.uuidString })
        pending.formUnion(valid.subtracting(deleted))
        deleted.formUnion(valid)
    }

    mutating func remote(_ ids: [String]) {
        deleted.formUnion(ids.compactMap { UUID(uuidString: $0)?.uuidString })
    }

    mutating func acknowledge(_ ids: [String]) {
        pending.subtract(ids)
    }

    func permits(_ id: UUID) -> Bool { !deleted.contains(id.uuidString) }
}
