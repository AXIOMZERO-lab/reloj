import SwiftUI
import WatchKit

private let amber = Color(red: 0.98, green: 0.68, blue: 0.24)
private let teal = Color(red: 0.39, green: 0.87, blue: 0.78)
private let panel = Color(red: 0.08, green: 0.11, blue: 0.14)

@main
struct ChronosWatchApp: App {
    @StateObject private var gps = GPS()
    @StateObject private var link = PhoneLink()
    @StateObject private var weather = MotoWeather()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TabView {
                MotoPage(gps: gps, link: link, weather: weather)
                ExplorerPage(gps: gps)
                LogPage(gps: gps, link: link)
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .preferredColorScheme(.dark)
            .onAppear {
                if let trip = gps.pendingTrip { link.saveTrip(trip); gps.acknowledgeTrip(trip.id) }
                if phase == .active { gps.begin(); link.syncTrips() }
            }
            .onDisappear { gps.end(); weather.cancel() }
            .onReceive(gps.$position) { position in
                if phase == .active { weather.update(position: position) }
            }
            .onChange(of: phase) { _, next in
                if next == .active { gps.begin(); link.syncTrips() }
                else { gps.end(); weather.cancel() }
            }
        }
    }
}

private struct Header: View {
    let subtitle: String
    let color: Color
    var body: some View {
        HStack {
            Text("CHRONOS").font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
            Spacer()
            Text(subtitle.uppercased()).font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}

private struct MetricCell: View {
    let title: String
    let value: String
    let unit: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                Text(unit).font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(panel, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct CompassDial: View {
    let heading: Double?
    let bearing: Double?
    var body: some View {
        ZStack {
            Circle().stroke(teal.opacity(0.25), lineWidth: 1)
            Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 1).padding(10)
            ForEach(0..<24, id: \.self) { i in
                Capsule().fill(i.isMultiple(of: 6) ? teal : Color.gray.opacity(0.5))
                    .frame(width: i.isMultiple(of: 6) ? 2 : 1, height: i.isMultiple(of: 6) ? 7 : 3)
                    .offset(y: -43).rotationEffect(.degrees(Double(i) * 15 - (heading ?? 0)))
            }
            if let heading {
                Image(systemName: "location.north.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(teal)
                Text("N").font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(teal).offset(y: -31)
                    .rotationEffect(.degrees(-heading))
                if let bearing {
                    Circle().fill(amber).frame(width: 7, height: 7)
                        .offset(y: -38).rotationEffect(.degrees(bearing - heading))
                }
            } else {
                Text("—").font(.title2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 100, height: 100)
        .accessibilityLabel("Brújula")
        .accessibilityValue(heading.map { "\(Int($0)) grados" } ?? "Sin lectura")
    }
}

private struct ExplorerPage: View {
    @ObservedObject var gps: GPS
    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Header(subtitle: "Explorer", color: teal)
                CompassDial(heading: gps.direction, bearing: gps.directionIsTrue ? gps.waypointBearing : nil)
                Text(gps.direction.map { "\(Int($0))°" } ?? "—")
                    .font(.system(size: 24, weight: .semibold, design: .monospaced))
                Text(gps.directionLabel).font(.caption2).foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    MetricCell(title: gps.altitudeSource, value: metric(gps.altitude), unit: "m")
                    MetricCell(title: "Presión", value: metric(gps.pressure), unit: "hPa")
                }
                if let position = gps.position {
                    Text("\(metric(position.coordinate.latitude, decimals: 5)), \(metric(position.coordinate.longitude, decimals: 5))")
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.75)
                } else { Text("Esperando ubicación").font(.caption2).foregroundStyle(.secondary) }
                if gps.waypoint != nil {
                    HStack(spacing: 5) {
                        MetricCell(title: "Punto", value: metric(gps.waypointDistance.map { $0 / 1000 }, decimals: 2), unit: "km")
                        MetricCell(title: "Dirección", value: metric(gps.waypointBearing), unit: "°")
                    }
                    Button("Borrar punto", role: .destructive) { gps.clearWaypoint() }
                        .font(.caption2)
                }
                Button {
                    if gps.markWaypoint() { WKInterfaceDevice.current().play(.success) }
                } label: {
                    Label(gps.waypoint == nil ? "Marcar ubicación" : "Actualizar punto", systemImage: "mappin")
                        .font(.system(size: 12, weight: .semibold))
                }
                .tint(teal).buttonStyle(.bordered)
                .disabled((gps.accuracy ?? 999) > 50 || gps.position == nil)
            }
        }
    }
}

private struct LogPage: View {
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Header(subtitle: "Bitácora", color: amber)
                if gps.recording {
                    Text(gps.sessionPaused ? "Sesión pausada" : "Sesión activa").font(.caption).foregroundStyle(.red)
                    Text(clockDuration(gps.elapsed)).font(.system(.title3, design: .monospaced))
                }
                if let trip = link.trips.first {
                    Text(trip.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2).foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        MetricCell(title: "Distancia", value: metric(trip.distance / 1000, decimals: 2), unit: "km")
                        MetricCell(title: "Máxima", value: metric(trip.maxSpeed), unit: "km/h")
                    }
                    Text("Duración: " + clockDuration(trip.duration)).font(.caption2)
                    if let ascent = trip.ascent { Text("Ascenso GPS estimado: " + metric(ascent) + " m").font(.caption2) }
                    Button("Sincronizar sesiones") { link.syncTrips() }.font(.caption2)
                    Text(link.syncStatus).font(.caption2).foregroundStyle(.secondary)
                } else { Text("Sin sesiones guardadas").font(.caption2).foregroundStyle(.secondary) }
                Divider()
                HStack {
                    Circle().fill(link.reachable ? teal : Color.gray).frame(width: 6, height: 6)
                    Text(link.status).font(.caption2)
                }
                Button("Ping iPhone") { link.ping() }
                    .disabled(!link.reachable).font(.caption2)
                Text(link.lastReply).font(.caption2).foregroundStyle(.secondary)
                Text("Registro GPS en primer plano; se pausa cuando el reloj suspende la app.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }
}
