import Foundation

enum ShortcutCommand: String, Codable, CaseIterable {
    case home, moto, explorer, log, environment, night, day

    // A complication may open only a known module. No URL can start or end a ride.
    var widgetURL: URL {
        URL(string: "chronos-module://" + rawValue)!
    }

    static func fromWidgetURL(_ url: URL) -> ShortcutCommand? {
        guard url.scheme?.lowercased() == "chronos-module",
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/",
              let host = url.host?.lowercased(),
              let command = ShortcutCommand(rawValue: host),
              [.home, .moto, .explorer, .log, .environment].contains(command) else { return nil }
        return command
    }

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
