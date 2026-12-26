import SwiftUI

@main
struct WatchLabApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.green)
                Text("AXIOMZERO")
                    .font(.headline)
                Text("Compilación de prueba")
                    .font(.caption2)
                    .multilineTextAlignment(.center)
            }
        }
    }
}
