import SwiftUI
import WatchKit

private let amber = Color(red: 0.98, green: 0.68, blue: 0.24)
private let teal = Color(red: 0.39, green: 0.87, blue: 0.78)
private let panel = Color(red: 0.08, green: 0.11, blue: 0.14)

@main
struct ChronosWatchApp: App {
    @StateObject private var gps = GPS()
    @StateObject private var link = PhoneLink()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TabView {
                MobilityPage(gps: gps, link: link)
                ExplorerPage(gps: gps)
                LogPage(gps: gps, link: link)
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .preferredColorScheme(.dark)
            .onAppear { if phase == .active { gps.begin() } }
            .onDisappear { gps.end() }
            .onChange(of: phase) { _, next in
                if next == .active { gps.begin() } else { gps.end() }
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

private struct SpeedDial: View {
    let value: Double?
    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(Color.white.opacity(0.10), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: 0.75 * min(1, max(0, (value ?? 0) / 160)))
                .stroke(amber, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(135))
            ForEach(0..<25, id: \.self) { index in
                Capsule().fill(index.isMultiple(of: 6) ? amber.opacity(0.8) : Color.gray.opacity(0.45))
                    .frame(width: index.isMultiple(of: 6) ? 2 : 1, height: index.isMultiple(of: 6) ? 7 : 4)
                    .offset(y: -49).rotationEffect(.degrees(-135 + Double(index) * 11.25))
            }
            VStack(spacing: 0) {
                Text(metric(value)).font(.system(size: 43, weight: .bold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
                Text("km/h").font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 116, height: 116)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Velocidad")
        .accessibilityValue(value.map { "\(Int($0)) kilómetros por hora" } ?? "Sin lectura")
    }
}

private struct MobilityPage: View {
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                Header(subtitle: "Mobility", color: amber)
                SpeedDial(value: gps.speed)
                HStack(spacing: 4) {
                    Circle().fill(gps.accuracy != nil ? teal : Color.gray).frame(width: 6, height: 6)
                    Text(gps.accuracy.map { "GPS ±\(Int($0)) m" } ?? gps.permission)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(gps.accuracy != nil ? teal : Color.secondary)
                    Spacer(minLength: 0)
                    if gps.recording { Text("REC").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(.red) }
                }
                HStack(spacing: 5) {
                    MetricCell(title: "Distancia", value: metric(gps.distance / 1000, decimals: 2), unit: "km")
                    MetricCell(title: "Altitud", value: metric(gps.altitude), unit: "m")
                }
                Button {
                    if gps.recording {
                        if let trip = gps.finishTrip() { link.saveTrip(trip); link.syncTrips() }
                        WKInterfaceDevice.current().play(.success)
                    } else {
                        gps.startTrip()
                        WKInterfaceDevice.current().play(.start)
                    }
                } label: {
                    Label(gps.recording ? "Finalizar sesión" : "Iniciar sesión", systemImage: gps.recording ? "stop.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .tint(gps.recording ? .red : amber)
                .buttonStyle(.bordered)
                if gps.recording {
                    Text(clockDuration(gps.elapsed)).font(.system(size: 11, design: .monospaced))
                }
            }
        }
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
                    MetricCell(title: "Altitud", value: metric(gps.altitude), unit: "m")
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
                    Text("Sesión activa").font(.caption).foregroundStyle(.red)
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
