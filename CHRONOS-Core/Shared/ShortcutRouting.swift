import Foundation

enum ShortcutCommand: String, Codable, CaseIterable {
    case home, moto, explorer, log, environment, night, day

    var destination: String? {
        switch self {
        case .night, .day: return nil
        default: return rawValue
        }
    }

    var appearance: String? {
        switch self {
        case .night, .day: return rawValue
        default: return nil
        }
    }
}

struct ShortcutRequest: Codable {
    let command: ShortcutCommand
    let issuedAt: Date

    func isFresh(now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(issuedAt)
        return age >= -2 && age <= 120
    }
}

struct ShortcutDecision: Equatable {
    let destination: String?
    let appearance: String?

    static func resolve(_ command: ShortcutCommand, recording: Bool, moving: Bool) -> ShortcutDecision {
        if let appearance = command.appearance {
            // A passive appearance change never starts, stops or modifies a trip.
            return ShortcutDecision(destination: nil, appearance: appearance)
        }
        if recording { return ShortcutDecision(destination: "moto", appearance: nil) }
        if moving { return ShortcutDecision(destination: nil, appearance: nil) }
        return ShortcutDecision(destination: command.destination, appearance: nil)
    }
}
