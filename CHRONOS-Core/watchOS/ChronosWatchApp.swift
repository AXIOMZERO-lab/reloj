import SwiftUI

@main
struct ChronosWatchApp: App {
    @StateObject private var gps = GPS()
    @StateObject private var link = PhoneLink()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(spacing: 6) {
                    Text("CHRONOS").font(.caption.monospaced()).foregroundStyle(.orange)
                    Text(gps.speed.map { String(format: "%.0f", $0) } ?? "—")
                        .font(.system(size: 58, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.55)
                        .lineLimit(1)
                    Text("km/h").font(.caption).foregroundStyle(.secondary)
                    Text(gps.accuracy.map { String(format: "Precisión ±%.0f m", $0) } ?? "Sin lectura GPS")
                        .font(.caption2)
                    Text(gps.permission).font(.caption2).foregroundStyle(.secondary)
                    Divider()
                    Button("Ping iPhone") { link.ping() }
                        .disabled(!link.reachable)
                    Text(link.status).font(.caption2).foregroundStyle(.secondary)
                    Text(link.lastReply).font(.caption2).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
            .onAppear { if phase == .active { gps.begin() } }
            .onDisappear { gps.end() }
            .onChange(of: phase) { _, next in
                if next == .active { gps.begin() } else { gps.end() }
            }
        }
    }
}
