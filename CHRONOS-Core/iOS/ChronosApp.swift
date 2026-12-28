import SwiftUI
import AppIntents

@main
struct ChronosApp: App {
    @StateObject private var link = PhoneLink()
    @State private var deleteTarget: TripSummary?
    @State private var confirmDelete = false
    @State private var confirmClear = false
    init() {
        ChronosPhoneShortcuts.updateAppShortcutParameters()
    }

    private let amber = Color(red: 0.98, green: 0.68, blue: 0.24)

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 15) {
                            Image(systemName: "applewatch").font(.system(size: 34)).foregroundStyle(amber)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("CHRONOS").font(.title2.bold())
                                Text(link.status).font(.subheadline).foregroundStyle(link.reachable ? Color.green : Color.secondary)
                            }
                            Spacer()
                        }
                        .padding()
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                        HStack {
                            Text("Bitácora de viajes").font(.headline)
                            Spacer()
                            if !link.trips.isEmpty {
                                Button("Borrar todo", role: .destructive) { confirmClear = true }
                                    .font(.caption)
                            }
                        }
                        if link.trips.isEmpty {
                            Text("Finaliza una sesión en el reloj para sincronizar sus métricas.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ForEach(link.trips) { trip in
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Text(trip.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption).foregroundStyle(.secondary)
                                        Spacer()
                                        Button(role: .destructive) { deleteTarget = trip; confirmDelete = true } label: {
                                            Image(systemName: "trash").font(.subheadline)
                                        }.buttonStyle(.plain).foregroundStyle(.red).accessibilityLabel("Borrar viaje")
                                    }
                                    Text(metric(trip.distance / 1000, decimals: 2) + " km")
                                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                                        .monospacedDigit().foregroundStyle(amber)
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text("TIEMPO TOTAL").font(.caption2).foregroundStyle(.secondary)
                                            Text(clockDuration(trip.wallDuration ?? trip.duration)).monospacedDigit()
                                        }
                                        Spacer()
                                        VStack(alignment: .leading) {
                                            Text("MÁXIMA GPS").font(.caption2).foregroundStyle(.secondary)
                                            Text(metric(trip.maxSpeed) + " km/h").monospacedDigit()
                                        }
                                        Spacer()
                                        VStack(alignment: .leading) {
                                            Text("MEDIA GPS").font(.caption2).foregroundStyle(.secondary)
                                            Text(metric(trip.averageSpeed, decimals: 1) + " km/h").monospacedDigit()
                                        }
                                    }.font(.subheadline)
                                    if let ascent = trip.ascent { Text("Ascenso GPS estimado: " + metric(ascent) + " m").font(.caption).foregroundStyle(.secondary) }
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("INCLINACIÓN MEDIA EST.").font(.caption2).foregroundStyle(.secondary)
                                            Text(metric(trip.averageLean, decimals: 1) + "°").font(.title3.bold()).monospacedDigit()
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 3) {
                                            Text("INCL. MÁXIMA EST.").font(.caption2).foregroundStyle(.secondary)
                                            Text(metric(trip.maxLean, decimals: 1) + "°").font(.title3.bold()).monospacedDigit()
                                        }
                                    }
                                    HStack {
                                        if let coverage = trip.speedCoverage {
                                            VStack(alignment: .trailing, spacing: 3) {
                                                Text("COBERTURA GPS").font(.caption2).foregroundStyle(.secondary)
                                                Text(metric(coverage * 100) + " %").font(.title3.bold()).monospacedDigit()
                                            }
                                        }
                                    }
                                    if trip.averageLean == nil {
                                        Text("Sin giros fiables para calcular la media.").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if let stats = trip.telemetry {
                                        Text("Velocidad medida: " + clockDuration(stats.speedSeconds) + " · Inclinación estimada: " + clockDuration(stats.leanSeconds))
                                            .font(.caption).foregroundStyle(.secondary)
                                        if let coverage = trip.speedCoverage, coverage < 0.8 {
                                            Text("Registro parcial: los intervalos sin señal no se estimaron.").font(.caption).foregroundStyle(.orange)
                                        }
                                    } else {
                                        Text("Recorrido histórico sin indicador de cobertura.").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                            }
                        }
                        Divider()
                        Text("Siri y atajos").font(.headline)
                        ShortcutsLink()
                        Button("Actualizar registro de atajos") {
                            ChronosPhoneShortcuts.updateAppShortcutParameters()
                        }.font(.caption)
                        Text("Los módulos Moto y Explorer se ejecutan en el reloj. Usa Atajos del Watch para abrirlos.")
                            .font(.caption).foregroundStyle(.secondary)
                        Divider()
                        Text("Conectividad").font(.headline)
                        Text(link.syncStatus).font(.caption).foregroundStyle(.secondary)
                        Button("Sincronizar borrados") { link.syncDeletions() }.font(.caption)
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
                .onAppear { link.syncDeletions() }
                .alert("¿Borrar este viaje?", isPresented: $confirmDelete) {
                    Button("Borrar", role: .destructive) {
                        if let deleteTarget { link.deleteTrip(deleteTarget.id) }
                        deleteTarget = nil
                    }
                    Button("Cancelar", role: .cancel) { deleteTarget = nil }
                } message: { Text("Se eliminará también del reloj al sincronizar.") }
                .alert("¿Vaciar bitácora?", isPresented: $confirmClear) {
                    Button("Borrar viajes", role: .destructive) { link.deleteAllTrips() }
                    Button("Cancelar", role: .cancel) {}
                } message: { Text("Borra los viajes guardados aquí y sus copias sincronizadas. No afecta un viaje activo.") }
            }
            .preferredColorScheme(.dark)
        }
    }
}
