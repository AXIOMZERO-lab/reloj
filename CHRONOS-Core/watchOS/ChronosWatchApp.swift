import SwiftUI
import WatchKit
import Combine

@main
struct ChronosWatchApp: App {
    @StateObject private var gps = GPS()
    @StateObject private var link = PhoneLink()
    @StateObject private var weather = MotoWeather()
    @StateObject private var appearance = ChronosAppearance()
    private let clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @Environment(\.scenePhase) private var phase

    init() {
        ChronosAppShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            ChronosShell(gps: gps, link: link, weather: weather)
            .environmentObject(appearance)
            .onReceive(clock) { _ in appearance.refresh() }
            .preferredColorScheme(.dark)
            .onAppear {
                if let trip = gps.pendingTrip, link.saveTrip(trip) { gps.acknowledgeTrip(trip.id) }
                if phase == .active { gps.begin(); link.syncTrips(); appearance.refresh() }
            }
            .onDisappear { gps.end(); weather.cancel() }
            .onReceive(gps.$position) { position in
                if phase == .active { weather.update(position: position) }
            }
            .onChange(of: phase) { _, next in
                if next == .active {
                    if let trip = gps.pendingTrip, link.saveTrip(trip) { gps.acknowledgeTrip(trip.id) }
                    gps.begin(); link.syncTrips(); appearance.refresh()
                }
                else if next == .background { gps.end(); weather.cancel() }
                else { weather.cancel() }
            }
        }
    }
}

private struct MetricCell: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    let title: String
    let value: String
    let unit: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(appearance.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).foregroundStyle(appearance.ink).font(.system(size: CGFloat(20 * appearance.scale), weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                Text(unit).font(.system(size: 9)).foregroundStyle(appearance.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(appearance.surface, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct CompassDial: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    let heading: Double?
    let bearing: Double?
    var body: some View {
        ZStack {
            Circle().stroke(appearance.secondaryAccent.opacity(0.25), lineWidth: 1)
            Circle().strokeBorder(appearance.line, lineWidth: 1).padding(10)
            ForEach(0..<24, id: \.self) { i in
                Capsule().fill(i.isMultiple(of: 6) ? appearance.secondaryAccent : appearance.muted.opacity(0.5))
                    .frame(width: i.isMultiple(of: 6) ? 2 : 1, height: i.isMultiple(of: 6) ? 7 : 3)
                    .offset(y: -43).rotationEffect(.degrees(Double(i) * 15 - (heading ?? 0)))
            }
            if let heading {
                Image(systemName: "location.north.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(appearance.secondaryAccent)
                Text("N").font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(appearance.secondaryAccent).offset(y: -31)
                    .rotationEffect(.degrees(-heading))
                if let bearing {
                    Circle().fill(appearance.accent).frame(width: 7, height: 7)
                        .offset(y: -38).rotationEffect(.degrees(bearing - heading))
                }
            } else {
                Text("—").font(.title2).foregroundStyle(appearance.muted)
            }
        }
        .frame(width: 100, height: 100)
        .accessibilityLabel("Brújula")
        .accessibilityValue(heading.map { "\(Int($0)) grados" } ?? "Sin lectura")
    }
}

struct ExplorerPage: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @State private var confirmWaypointRemoval = false
    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                CompassDial(heading: gps.direction, bearing: gps.directionIsTrue ? gps.waypointBearing : nil)
                Text(gps.direction.map { "\(Int($0))°" } ?? "—")
                    .font(.system(size: CGFloat(24 * appearance.scale), weight: .semibold, design: .monospaced))
                Text(gps.directionLabel).font(.caption2).foregroundStyle(appearance.muted)
                Text(gps.quality).font(.caption2).foregroundStyle(gps.goodSignal ? appearance.secondaryAccent : appearance.muted)
                HStack(spacing: 5) {
                    MetricCell(title: gps.altitudeSource, value: metric(gps.altitude), unit: "m")
                    MetricCell(title: "Presión", value: metric(gps.pressure), unit: "hPa")
                }
                if let position = gps.position {
                    Text("\(metric(position.coordinate.latitude, decimals: 5)), \(metric(position.coordinate.longitude, decimals: 5))")
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(appearance.muted)
                        .lineLimit(1).minimumScaleFactor(0.75)
                } else { Text("Esperando ubicación").font(.caption2).foregroundStyle(appearance.muted) }
                if gps.waypoint != nil {
                    HStack(spacing: 5) {
                        MetricCell(title: "Punto", value: metric(gps.waypointDistance.map { $0 / 1000 }, decimals: 2), unit: "km")
                        MetricCell(title: "Dirección", value: metric(gps.waypointBearing), unit: "°")
                    }
                    Button("Borrar punto", role: .destructive) { confirmWaypointRemoval = true }
                        .font(.caption2)
                }
                Button {
                    if gps.markWaypoint() { WKInterfaceDevice.current().play(.success) }
                } label: {
                    Label(gps.waypoint == nil ? "Marcar ubicación" : "Actualizar punto", systemImage: "mappin")
                        .font(.system(size: 12, weight: .semibold))
                }
                .tint(appearance.secondaryAccent).buttonStyle(.bordered)
                .disabled((gps.accuracy ?? 999) > 50 || gps.position.map { MotoMath.fresh($0.timestamp, limit: 5) } != true)
            }
        }
        .alert("¿Borrar punto guardado?", isPresented: $confirmWaypointRemoval) {
            Button("Borrar", role: .destructive) { gps.clearWaypoint() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Se elimina el punto de referencia. Los viajes y mapas no cambian.") }
    }
}

struct LogPage: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    @State private var selected: TripSummary?
    @State private var deleteTarget: TripSummary?
    @State private var confirmDelete = false
    @State private var confirmClear = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Kilometraje total", systemImage: "gauge").font(.caption2).foregroundStyle(appearance.muted)
                    Text(metric(link.totalDistance / 1000, decimals: 2) + " km")
                        .font(.system(size: CGFloat(27 * appearance.scale), weight: .heavy, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(appearance.accent)
                    Text("\(link.totalTrips) viajes · " + clockDuration(link.totalTime))
                        .font(.caption2).foregroundStyle(appearance.muted).lineLimit(1).minimumScaleFactor(0.65)
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8).background(appearance.surface, in: RoundedRectangle(cornerRadius: 12))
                if gps.recording {
                    Text(gps.sessionPaused ? "Sesión pausada" : "Sesión activa").font(.caption).foregroundStyle(appearance.accent)
                    Text(clockDuration(gps.elapsed)).font(.system(.title3, design: .monospaced))
                }
                Button("Sincronizar bitácora") { link.syncTrips() }.font(.caption2)
                if link.trips.isEmpty {
                    Text("Sin sesiones guardadas").font(.caption2).foregroundStyle(appearance.muted)
                } else {
                    Text(link.syncStatus).font(.caption2).foregroundStyle(appearance.muted)
                    Button("Borrar bitácora", role: .destructive) { confirmClear = true }.font(.caption2)
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(link.trips) { trip in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(trip.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2).foregroundStyle(appearance.muted)
                                    Spacer()
                                    Button(role: .destructive) { deleteTarget = trip; confirmDelete = true } label: {
                                        Image(systemName: "trash").font(.caption)
                                    }.buttonStyle(.plain).accessibilityLabel("Borrar viaje")
                                }
                                HStack(spacing: 5) {
                                    MetricCell(title: "Distancia", value: metric(trip.distance / 1000, decimals: 2), unit: "km")
                                    MetricCell(title: "Máxima GPS", value: metric(trip.maxSpeed), unit: "km/h")
                                }
                                HStack(spacing: 5) {
                                    MetricCell(title: "Media", value: metric(trip.averageSpeed, decimals: 1), unit: "km/h")
                                    MetricCell(title: "Incl. giros est.", value: metric(trip.averageLean, decimals: 1), unit: "°")
                                }
                                Button("Ver estadísticas") { selected = trip }.font(.caption2)
                                Text("Tiempo total: " + clockDuration(trip.wallDuration ?? trip.duration)).font(.caption2)
                                if let ascent = trip.ascent { Text("Ascenso GPS estimado: " + metric(ascent) + " m").font(.caption2) }
                                if let coverage = trip.speedCoverage {
                                    Text("Cobertura velocidad: " + metric(coverage * 100) + " %")
                                        .font(.caption2).foregroundStyle(coverage >= 0.8 ? appearance.secondaryAccent : appearance.muted)
                                } else {
                                    Text("Cobertura no disponible").font(.caption2).foregroundStyle(appearance.muted)
                                }
                                if let stats = trip.telemetry {
                                    Text("Inclinación estimada en giros válidos: " + clockDuration(stats.leanSeconds))
                                        .font(.caption2).foregroundStyle(appearance.muted)
                                }
                            }
                            Divider()
                        }
                    }
                }
                Divider()
                HStack {
                    Circle().fill(link.reachable ? appearance.secondaryAccent : appearance.muted).frame(width: 6, height: 6)
                    Text(link.status).font(.caption2)
                }
                Button("Ping iPhone") { link.ping() }
                    .disabled(!link.reachable).font(.caption2)
                Text(link.lastReply).font(.caption2).foregroundStyle(appearance.muted)
                Text("Registro GPS solicitado en segundo plano durante el viaje. La cobertura indica los intervalos realmente medidos.")
                    .font(.system(size: 10)).foregroundStyle(appearance.muted)
            }
        }
        .sheet(item: $selected) { trip in
            RideReportView(trip: trip).environmentObject(appearance)
        }
        .alert("¿Borrar este viaje?", isPresented: $confirmDelete) {
            Button("Borrar", role: .destructive) {
                if let deleteTarget { link.deleteTrip(deleteTarget.id) }
                deleteTarget = nil
            }
            Button("Cancelar", role: .cancel) { deleteTarget = nil }
        } message: { Text("Se eliminará también del iPhone al sincronizar.") }
        .alert("¿Vaciar bitácora?", isPresented: $confirmClear) {
            Button("Borrar viajes", role: .destructive) { link.deleteAllTrips() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Borra todos los viajes guardados aquí y sus copias sincronizadas. No afecta un viaje activo ni el kilometraje acumulado.") }
    }
}

struct RideReportView: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @Environment(\.dismiss) private var dismiss
    let trip: TripSummary

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                Label("Viaje guardado", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(appearance.secondaryAccent)
                Text(trip.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(appearance.muted)
                Text(metric(trip.distance / 1000, decimals: 2) + " km")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(appearance.accent).monospacedDigit()
                HStack(spacing: 5) {
                    MetricCell(title: "Máx. GPS", value: metric(trip.maxSpeed), unit: "km/h")
                    MetricCell(title: "Media", value: metric(trip.averageSpeed, decimals: 1), unit: "km/h")
                }
                HStack(spacing: 5) {
                    MetricCell(title: "Incl. media", value: metric(trip.averageLean, decimals: 1), unit: "°")
                    MetricCell(title: "Incl. máxima", value: metric(trip.maxLean, decimals: 1), unit: "°")
                }
                Text("Tiempo total · " + clockDuration(trip.wallDuration ?? trip.duration))
                    .font(.caption2).monospacedDigit()
                if let ascent = trip.ascent { Text("Ascenso est. · " + metric(ascent) + " m").font(.caption2) }
                if let coverage = trip.speedCoverage {
                    Text("Cobertura velocidad · " + metric(coverage * 100) + "%")
                        .font(.caption2).foregroundStyle(coverage >= 0.8 ? appearance.secondaryAccent : appearance.muted)
                } else { Text("Cobertura no disponible").font(.caption2).foregroundStyle(appearance.muted) }
                if let stats = trip.telemetry {
                    Text("Giros estimados · " + String(stats.leanSamples) + " muestras")
                        .font(.caption2).foregroundStyle(appearance.muted)
                }
                if trip.averageLean == nil {
                    Text("Sin giros fiables para calcular la media.").font(.caption2).foregroundStyle(appearance.muted)
                } else {
                    Text("Inclinación estimada por GPS, no medida directamente.").font(.caption2).foregroundStyle(appearance.muted)
                }
                Button("Cerrar") { dismiss() }.tint(appearance.accent)
            }.padding(.horizontal, 3)
        }
    }
}
