import SwiftUI
@main struct WatchLabApp: App {
    var body: some Scene {
        WindowGroup {
            VStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("AXIOMZERO")
                Text("Prueba watchOS").font(.caption2)
            }
        }
    }
}
