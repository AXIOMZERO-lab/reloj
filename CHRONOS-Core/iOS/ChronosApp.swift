import SwiftUI

@main
struct ChronosApp: App {
    @StateObject private var link = PhoneLink()
    private let amber = Color(red: 0.98, green: 0.68, blue: 0.24)

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 15) {
                            Image(systemName: "applewatch").font(.system(size: 34)).foregroundStyle(amber)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Fusion").font(.title2.bold())
                                Text(link.status).font(.subheadline).foregroundStyle(link.reachable ? Color.green : Color.secondary)
                            }
                            Spacer()
                        }
                        .padding()
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                        Text("Bitácora de sesiones").font(.headline)
                        if link.trips.isEmpty {
                            Text("Finaliza una sesión en el reloj para sincronizar sus métricas.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ForEach(link.trips) { trip in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(trip.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(metric(trip.distance / 1000, decimals: 2) + " km")
                                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                                        .monospacedDigit().foregroundStyle(amber)
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text("TIEMPO ACTIVO").font(.caption2).foregroundStyle(.secondary)
                                            Text(clockDuration(trip.duration)).monospacedDigit()
                                        }
                                        Spacer()
                                        VStack(alignment: .leading) {
                                            Text("MÁXIMA").font(.caption2).foregroundStyle(.secondary)
                                            Text(metric(trip.maxSpeed) + " km/h").monospacedDigit()
                                        }
                                        Spacer()
                                        VStack(alignment: .leading) {
                                            Text("MEDIA").font(.caption2).foregroundStyle(.secondary)
                                            Text(metric(trip.averageSpeed, decimals: 1) + " km/h").monospacedDigit()
                                        }
                                    }.font(.subheadline)
                                    if let ascent = trip.ascent { Text("Ascenso GPS estimado: " + metric(ascent) + " m").font(.caption).foregroundStyle(.secondary) }
                                }
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                            }
                        }
                        Divider()
                        Text("Conectividad").font(.headline)
                        Text(link.syncStatus).font(.caption).foregroundStyle(.secondary)
                        if link.log.isEmpty {
                            Text("Pulsa Ping iPhone desde la bitácora del reloj.").font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(link.log.enumerated()), id: \.offset) { entry in
                                Text(entry.element).font(.system(.caption, design: .monospaced))
                            }
                        }
                    }
                    .padding()
                }
                .navigationTitle("CHRONOS")
            }
            .preferredColorScheme(.dark)
        }
    }
}
