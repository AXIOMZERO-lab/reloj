import AppIntents

// This action opens the phone's real trip history, never claims to launch the watch.
struct OpenPhoneLogIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir bitácora en iPhone"
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        return .result()
    }
}

struct ChronosPhoneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenPhoneLogIntent(),
                    phrases: ["Abrir bitácora en iPhone con \(.applicationName)",
                              "Ver viajes en iPhone con \(.applicationName)"],
                    shortTitle: "Bitácora iPhone", systemImageName: "book.closed")
    }
}
