import Foundation
import AppIntents

// Executed in the watch app itself, not in an extension or the iPhone companion.
@MainActor
enum ChronosIntentMailbox {
    private static let key = "chronos.shortcut.pending.v1"
    static let received = Notification.Name("chronos.shortcut.received")

    static func submit(_ command: ShortcutCommand) {
        let request = ShortcutRequest(command: command, issuedAt: Date())
        if let data = try? JSONEncoder().encode(request) {
            UserDefaults.standard.set(data, forKey: key)
            NotificationCenter.default.post(name: received, object: nil)
        }
    }

    static func consume() -> ShortcutRequest? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        UserDefaults.standard.removeObject(forKey: key)
        guard let request = try? JSONDecoder().decode(ShortcutRequest.self, from: data),
              request.isFresh() else { return nil }
        return request
    }
}

struct OpenChronosIntent: AppIntent {
    static var title: LocalizedStringResource = "Menú AXIORVAN"
    static var openAppWhenRun: Bool { true } // watchOS 10–11 compatibility
    @available(watchOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        ChronosIntentMailbox.submit(.home)
        return .result()
    }
}

struct OpenMotoIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir Moto"
    static var openAppWhenRun: Bool { true } // watchOS 10–11 compatibility
    @available(watchOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        ChronosIntentMailbox.submit(.moto)
        return .result()
    }
}

struct OpenExplorerIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir Explorer"
    static var openAppWhenRun: Bool { true } // watchOS 10–11 compatibility
    @available(watchOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        ChronosIntentMailbox.submit(.explorer)
        return .result()
    }
}

struct OpenLogIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir Bitácora"
    static var openAppWhenRun: Bool { true } // watchOS 10–11 compatibility
    @available(watchOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        ChronosIntentMailbox.submit(.log)
        return .result()
    }
}

struct OpenEnvironmentIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir Entorno"
    static var openAppWhenRun: Bool { true } // watchOS 10–11 compatibility
    @available(watchOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        ChronosIntentMailbox.submit(.environment)
        return .result()
    }
}

struct ChronosNightIntent: AppIntent {
    static var title: LocalizedStringResource = "Modo nocturno"
    static var openAppWhenRun: Bool { true } // watchOS 10–11 compatibility
    @available(watchOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        ChronosIntentMailbox.submit(.night)
        return .result()
    }
}

struct ChronosDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Modo diurno"
    static var openAppWhenRun: Bool { true } // watchOS 10–11 compatibility
    @available(watchOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        ChronosIntentMailbox.submit(.day)
        return .result()
    }
}

struct ChronosAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenChronosIntent(),
                    phrases: ["Menú de \(.applicationName)", "Abrir menú de \(.applicationName)"],
                    shortTitle: "Menú AXIORVAN", systemImageName: "square.grid.2x2")
        AppShortcut(intent: OpenMotoIntent(),
                    phrases: ["Modo Moto de \(.applicationName)", "Abrir Moto en \(.applicationName)"],
                    shortTitle: "Abrir Moto", systemImageName: "gauge")
        AppShortcut(intent: OpenExplorerIntent(),
                    phrases: ["Explorador de \(.applicationName)", "Abrir Explorer en \(.applicationName)"],
                    shortTitle: "Abrir Explorer", systemImageName: "location.north.line")
        AppShortcut(intent: OpenLogIntent(),
                    phrases: ["Bitácora de \(.applicationName)", "Abrir bitácora en \(.applicationName)"],
                    shortTitle: "Abrir Bitácora", systemImageName: "book.closed")
        AppShortcut(intent: OpenEnvironmentIntent(),
                    phrases: ["Entorno de \(.applicationName)", "Abrir entorno en \(.applicationName)"],
                    shortTitle: "Abrir Entorno", systemImageName: "cloud.sun")
        AppShortcut(intent: ChronosNightIntent(),
                    phrases: ["Modo nocturno de \(.applicationName)", "Activar noche en \(.applicationName)"],
                    shortTitle: "Modo nocturno", systemImageName: "moon.fill")
        AppShortcut(intent: ChronosDayIntent(),
                    phrases: ["Modo diurno de \(.applicationName)", "Activar día en \(.applicationName)"],
                    shortTitle: "Modo diurno", systemImageName: "sun.max")
    }
}
