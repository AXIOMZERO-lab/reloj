import SwiftUI
import WatchKit

struct MotoPage: View {
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    @ObservedObject var weather: MotoWeather
    @AppStorage("chronos.moto.rotation") private var rotation = 0
    @State private var showSettings = false
    private let amber = Color(red: 0.98, green: 0.68, blue: 0.24)
    private let teal = Color(red: 0.39, green: 0.87, blue: 0.78)
    private var angle: Int { MotoMath.normalizedRotation(rotation) }
    private var moving: Bool { (gps.speed ?? 0) > 3 }
    private var reading: MotoWeather.Reading? { weather.validReading(for: gps.position) }
    private var wind: MotoMath.Wind? {
        guard let reading, let course = gps.course, let speed = gps.speed, speed >= 5 else { return nil }
        return MotoMath.wind(speed: reading.speed, from: reading.direction, course: course, vehicleSpeed: speed)
    }

    var body: some View {
        GeometryReader { geometry in
            let sideways = angle == 90 || angle == 270
            let width = sideways ? geometry.size.height : geometry.size.width
            let height = sideways ? geometry.size.width : geometry.size.height
            dashboard(wide: width > height, height: height)
                .frame(width: width, height: height)
                .rotationEffect(.degrees(Double(angle)))
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .sheet(isPresented: $showSettings) { settings }
    }

    private func dashboard(wide: Bool, height: CGFloat) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Text("CHRONOS").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(amber)
                Spacer(minLength: 0)
                Text(gps.quality).font(.system(size: 9, weight: .medium)).foregroundStyle(gps.goodSignal ? teal : Color.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 13, weight: .semibold))
                        .frame(width: 26, height: 24)
                }.buttonStyle(.plain).accessibilityLabel("Ajustes de Moto")
                    .disabled(gps.recording || moving)
            }
            if wide {
                HStack(spacing: 6) {
                    speedPanel(size: min(43, height * 0.28)).frame(maxWidth: .infinity)
                    VStack(spacing: 5) { metrics; tripStatus }.frame(maxWidth: .infinity)
                }.frame(maxHeight: .infinity)
            } else {
                speedPanel(size: min(49, height * 0.22))
                metrics
                tripStatus
            }
            Button {
                if gps.recording {
                    if let trip = gps.finishTrip() {
                        link.saveTrip(trip)
                        gps.acknowledgeTrip(trip.id)
                        link.syncTrips()
                    }
                    WKInterfaceDevice.current().play(.success)
                } else {
                    gps.startTrip()
                    WKInterfaceDevice.current().play(.start)
                }
            } label: {
                Label(gps.recording ? "Finalizar" : "Iniciar viaje", systemImage: gps.recording ? "stop.fill" : "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 34)
                    .foregroundStyle(gps.recording ? Color.red : amber)
                    .background((gps.recording ? Color.red : amber).opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
                .disabled(moving || (!gps.recording && !gps.goodSignal))
        }.padding(.horizontal, 3).padding(.vertical, 2)
    }

    private func speedPanel(size: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(metric(gps.speed)).font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(.white)
            Text("km/h").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity)
    }

    private var metrics: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                cell("Inclin. est.", gps.lean.map { metric(abs($0)) + "° " + ($0 > 0 ? "D" : "I") } ?? "—", color: teal)
                cell(wind == nil ? "Viento meteo." : "Viento lat. est.", wind.map { metric(abs($0.lateral)) + " " + ($0.lateral >= 0 ? "D" : "I") } ?? metric(reading?.speed), unit: "km/h", color: teal)
            }
            HStack(spacing: 4) {
                cell("Distancia", metric(gps.distance / 1000, decimals: 2), unit: "km")
                cell("Altitud", metric(gps.altitude), unit: "m")
            }
        }
    }

    private func cell(_ title: String, _ value: String, unit: String = "", color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.75)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.65)
                if !unit.isEmpty { Text(unit).font(.system(size: 9)).foregroundStyle(.secondary) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(5).background(Color(red: 0.08, green: 0.11, blue: 0.14), in: RoundedRectangle(cornerRadius: 9))
            .accessibilityElement(children: .combine)
    }

    private var tripStatus: some View {
        HStack(spacing: 4) {
            Circle().fill(gps.recording ? Color.red : Color.gray).frame(width: 5, height: 5)
            Text(gps.recording ? (gps.sessionPaused ? "Pausa" : "REC") : "Listo").font(.system(size: 9, weight: .semibold))
            Spacer(minLength: 1)
            Text(clockDuration(gps.elapsed)).font(.system(size: 10, design: .monospaced)).monospacedDigit()
        }.foregroundStyle(gps.recording ? .white : Color.secondary)
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Modo Moto").font(.headline)
                Text("Orientación de la pantalla").font(.caption)
                Picker("Rotación", selection: $rotation) {
                    ForEach([0, 90, 180, 270], id: \.self) { value in Text("\(value)°").tag(value) }
                }
                Toggle("Meteorología", isOn: Binding(get: { weather.enabled }, set: {
                    weather.setEnabled($0)
                    if $0 { weather.update(position: gps.position) }
                }))
                Text("Opcional: envía ubicación aproximada a Open-Meteo para estimar el viento y la lluvia. No es una medición local.")
                    .font(.caption2).foregroundStyle(.secondary)
                Text(weather.status).font(.caption2).foregroundStyle(.secondary)
                if let accuracy = gps.speedAccuracy { Text("Precisión de velocidad: ± " + metric(accuracy, decimals: 1) + " km/h") }
                if let reading {
                    Text("Viento: " + metric(reading.speed) + " km/h · " + metric(reading.direction) + "°")
                    Text("Ráfagas est.: " + metric(reading.gust) + " km/h")
                    Text("Temperatura: " + metric(reading.temperature) + " °C")
                    Text("Actualizado: " + reading.date.formatted(date: .omitted, time: .shortened))
                    if let wind {
                        Text((wind.head >= 0 ? "Frontal: " : "Posterior: ") + metric(abs(wind.head)) + " km/h")
                        Text("Aparente est.: " + metric(wind.apparent) + " km/h")
                    }
                }
                Text("Inclinación estimada por giro y GPS, no por la posición física de la moto. No usar para decidir maniobras.")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Registro en primer plano; configurar y consultar en reposo.")
                    .font(.caption2).foregroundStyle(.secondary)
                Button("Cerrar") { showSettings = false }.buttonStyle(.borderedProminent).tint(amber)
            }.font(.caption)
        }.padding(.horizontal, 4)
    }
}
