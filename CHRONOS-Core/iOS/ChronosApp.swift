import SwiftUI
import AppIntents
import UniformTypeIdentifiers

@main
struct ChronosApp: App {
    @StateObject private var link = PhoneLink()
    @State private var showAtlasImporter = false
    @State private var confirmMapRemoval = false
    @State private var importError: String?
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
                    LazyVStack(alignment: .leading, spacing: 18) {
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
                        AtlasTransferPanel(link: link, sender: link.atlasSender,
                            importError: importError, onImport: { showAtlasImporter = true; importError = nil },
                            onRemove: { confirmMapRemoval = true })
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Kilometraje acumulado", systemImage: "gauge.with.dots.needle.67percent").font(.headline)
                            Text(metric(link.totalDistance / 1000, decimals: 2) + " km")
                                .font(.system(size: 42, weight: .heavy, design: .rounded))
                                .monospacedDigit().foregroundStyle(amber)
                            HStack {
                                Label("\(link.totalTrips) viajes", systemImage: "road.lanes")
                                Spacer()
                                Text(clockDuration(link.totalTime)).monospacedDigit()
                            }.font(.caption).foregroundStyle(.secondary)
                            Text("Incluye los viajes registrados desde esta versión y los conservados anteriormente. Borrar la bitácora no reduce este total.")
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding().frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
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
                .fileImporter(isPresented: $showAtlasImporter, allowedContentTypes: [UTType(filenameExtension: "atlas") ?? .data]) { result in
                    switch result {
                    case .success(let url): link.importAtlas(url)
                    case .failure(let error): importError = error.localizedDescription
                    }
                }
                .onAppear { link.syncDeletions() }
                .alert("¿Eliminar mapa del iPhone?", isPresented: $confirmMapRemoval) {
                    Button("Eliminar", role: .destructive) { link.removeLocalAtlas() }
                    Button("Cancelar", role: .cancel) {}
                } message: { Text("Libera espacio del iPhone sin borrar el mapa ya instalado en el reloj ni tus viajes. Si necesitas enviarlo de nuevo, tendrás que importarlo otra vez.") }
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
                } message: { Text("Borra los viajes guardados aquí y sus copias sincronizadas. No afecta un viaje activo ni el kilometraje acumulado.") }
            }
            .preferredColorScheme(.dark)
        }
    }
}

private struct AtlasTransferPanel: View {
    @ObservedObject var link: PhoneLink
    @ObservedObject var sender: AtlasSender
    let importError: String?
    let onImport: () -> Void
    let onRemove: () -> Void
    @State private var confirmCancel = false
    private let accent = Color(red: 0.25, green: 0.88, blue: 0.76)
    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Atlas · Mapas offline", systemImage: "map").font(.headline).foregroundStyle(accent)
            Text(link.atlasStatus).font(.caption).foregroundStyle(.secondary)
            if let importError { Text(importError).font(.caption).foregroundStyle(.orange) }
            if AtlasStore.installed { Text("En iPhone: " + AtlasStore.size).font(.caption) }
            if let plan = sender.plan {
                HStack {
                    Text("Colombia").font(.headline)
                    Spacer()
                    Image(systemName: "applewatch").foregroundStyle(accent)
                }
                Text(String(Int(sender.fraction * 100)) + "%")
                    .font(.system(size: 38, weight: .heavy, design: .rounded)).monospacedDigit().foregroundStyle(accent)
                ProgressView(value: sender.fraction).tint(accent)
                HStack {
                    Text(size(sender.confirmed) + " / " + size(plan.total) + " confirmados")
                    Spacer()
                    if sender.rate > 0 && !sender.paused {
                        let remaining = Double(max(0, plan.total - sender.confirmed)) / sender.rate
                        Text("≈ " + clockDuration(min(remaining, 86400)))
                    }
                }.font(.caption2).foregroundStyle(.secondary)
                Label("Importación validada", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(accent)
                Label(sender.status, systemImage: sender.paused ? "pause.circle" : "arrow.right.arrow.left")
                    .font(.caption).foregroundStyle(.secondary)
                Label("Instalación final pendiente", systemImage: "circle").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(sender.paused ? "Reanudar" : "Pausar") {
                        if sender.paused { sender.start() } else { sender.pause() }
                    }.buttonStyle(.borderedProminent).tint(accent)
                    Button("Cancelar", role: .destructive) { confirmCancel = true }.buttonStyle(.bordered)
                }
            } else {
                if sender.done {
                    Label(sender.status, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(accent)
                } else { Text(sender.status).font(.caption).foregroundStyle(.secondary) }
                Button("Importar Colombia.atlas", action: onImport)
                    .buttonStyle(.bordered).disabled(link.atlasBusy)
                Button("Enviar mapa al Apple Watch") { link.sendAtlas() }
                    .buttonStyle(.borderedProminent).tint(accent)
                    .disabled(!AtlasStore.installed || link.atlasBusy)
                if AtlasStore.installed {
                    Button("Eliminar copia del iPhone", role: .destructive, action: onRemove)
                        .font(.caption).disabled(link.atlasBusy)
                }
                if link.atlasBusy { ProgressView() }
            }
            Text("La pausa conserva los bloques confirmados. Cancelar solicita eliminar la descarga parcial del reloj. El mapa instalado se conserva.")
                .font(.caption2).foregroundStyle(.secondary)
        }.padding().frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        .alert("¿Cancelar y liberar descarga parcial?", isPresented: $confirmCancel) {
            Button("Cancelar envío", role: .destructive) { sender.cancel() }
            Button("Continuar", role: .cancel) {}
        } message: { Text("Se eliminan los bloques parciales cuando el reloj reciba la orden. No se elimina el mapa instalado.") }
    }
}
