import SwiftUI
import WatchKit

struct MotoPage: View {
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    @ObservedObject var weather: MotoWeather
    @EnvironmentObject private var appearance: ChronosAppearance
    let onHome: () -> Void
    let onSettings: () -> Void
    @State private var completedTrip: TripSummary?

    private var angle: Int { MotoMath.normalizedRotation(appearance.rotation) }
    private var moving: Bool { (gps.speed ?? 0) > 3 }
    private var locked: Bool { gps.recording || moving }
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
            dashboard(wide: sideways, width: width, height: height)
                .frame(width: width, height: height)
                .rotationEffect(.degrees(Double(angle)))
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }.background(Color.black)
            .sheet(item: $completedTrip) { trip in
                RideReportView(trip: trip).environmentObject(appearance)
            }
    }

    private func dashboard(wide: Bool, width: CGFloat, height: CGFloat) -> some View {
        let factor = CGFloat(appearance.speedScale)
        let mainHeight = max(30, height - (wide ? 119 : (appearance.showLean || appearance.showWind ? 158 : 110)))
        return VStack(spacing: 3) {
            HStack(spacing: 3) {
                Button(action: onHome) {
                    Image(systemName: "square.grid.2x2").font(.system(size: 13, weight: .semibold))
                        .frame(width: 40, height: 36).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(appearance.accent)
                    .disabled(locked).accessibilityLabel("Menú principal")
                Text("MOTO").font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(0.4).foregroundStyle(appearance.ink).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 1)
                Circle().fill(gps.goodSignal ? appearance.secondaryAccent : appearance.muted).frame(width: 5, height: 5)
                Text(gps.quality).font(.system(size: 9, weight: .medium))
                    .foregroundStyle(gps.goodSignal ? appearance.secondaryAccent : appearance.muted)
                    .lineLimit(1).minimumScaleFactor(0.65)
                Button(action: onSettings) {
                    Image(systemName: "gearshape").font(.system(size: 13, weight: .semibold))
                        .frame(width: 40, height: 36).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(appearance.muted)
                    .disabled(locked).accessibilityLabel("Ajustes")
            }.frame(height: 36)

            if wide {
                HStack(spacing: 5) {
                    speedPanel(font: min(width * 0.43, mainHeight * 0.78) * factor)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if appearance.showLean || appearance.showWind {
                        Rectangle().fill(appearance.line).frame(width: 1).padding(.vertical, 3)
                        VStack(spacing: 3) {
                            if appearance.showLean { leanPanel(compact: true) }
                            if appearance.showWind { windPanel }
                        }.frame(width: max(56, width * 0.38))
                    }
                }.frame(maxHeight: .infinity)
            } else {
                speedPanel(font: min(width * 0.40, max(30, mainHeight * 0.86)) * factor)
                    .frame(maxHeight: .infinity)
                if appearance.showLean || appearance.showWind {
                    HStack(spacing: 6) {
                        if appearance.showLean { leanPanel(compact: false) }
                        if appearance.showLean && appearance.showWind {
                            Rectangle().fill(appearance.line).frame(width: 1).padding(.vertical, 2)
                        }
                        if appearance.showWind { windPanel }
                    }.frame(height: 45)
                }
            }
            Rectangle().fill(appearance.line).frame(height: 1)
            HStack(spacing: 4) {
                footer("DIST.", metric(gps.distance / 1000, decimals: 2), "km")
                Rectangle().fill(appearance.line).frame(width: 1).padding(.vertical, 2)
                footer("ALT.", metric(gps.altitude), "m")
            }.frame(height: 23)
            HStack(spacing: 4) {
                Circle().fill(gps.recording ? appearance.accent : appearance.muted).frame(width: 5, height: 5)
                Text(gps.recording ? (gps.sessionPaused ? "Pausa" : (gps.automaticRide ? "AUTO REC" : (gps.backgroundEnabled ? "REC" : "REC FG"))) : (gps.autoArmed ? "AUTO" : "Listo"))
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(appearance.muted)
                Text(clockDuration(gps.recording ? gps.elapsed : 0))
                    .font(.system(size: 10, design: .monospaced)).monospacedDigit().foregroundStyle(appearance.ink)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 1)
                Button(action: toggleTrip) {
                    Label(gps.recording ? "Finalizar" : "Iniciar", systemImage: gps.recording ? "stop.fill" : "play.fill")
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(gps.recording ? appearance.ink : appearance.accent)
                        .padding(.horizontal, 10).frame(minHeight: 40).contentShape(Rectangle())
                        .background(appearance.accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).disabled(moving || (!gps.recording && !gps.goodSignal))
            }.frame(height: 41)
        }.padding(.horizontal, 3).padding(.vertical, 2)
    }

    private func speedPanel(font: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(metric(gps.speed))
                .font(.system(size: max(30, font), weight: .heavy, design: .default))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(gps.speedSource == "Última lectura" ? appearance.muted : appearance.ink).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Velocidad " + metric(gps.speed) + " kilómetros por hora")
            HStack(spacing: 3) {
                Text("km/h").font(.system(size: 11, weight: .medium))
                Text("· " + gps.speedSource).font(.system(size: 8, weight: .medium)).lineLimit(1).minimumScaleFactor(0.65)
                if let uncertainty = gps.speedAccuracy {
                    Text("±" + metric(uncertainty)).font(.system(size: 8, weight: .medium)).monospacedDigit().lineLimit(1)
                }
            }.foregroundStyle(appearance.muted)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func leanPanel(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(gps.leanIsRecent ? "ÚLT. INCL. EST." : gps.lean == nil ? (gps.goodSignal ? "INCL. EST. · —" : "SIN GPS") : "INCL. GPS EST.").font(.system(size: 9, weight: .semibold)).foregroundStyle(appearance.muted)
                .lineLimit(1)
            HStack(spacing: 2) {
                Text(gps.lean.map { metric(abs($0)) + "° " + ($0 > 0 ? "D" : "I") } ?? "—")
                    .font(.system(size: CGFloat(21 * appearance.scale), weight: .bold, design: .rounded))
                    .foregroundStyle(gps.leanIsRecent ? appearance.muted : appearance.accent).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                if !compact || gps.lean != nil { LeanIndicator(lean: gps.leanIsRecent ? nil : gps.lean, accent: appearance.accent, secondary: appearance.secondaryAccent, line: appearance.line).frame(width: compact ? 27 : 38, height: 20) }
            }

        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }

    private var windPanel: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(wind == nil ? "VIENTO METEO." : "VIENTO LAT. EST.")
                .font(.system(size: 8, weight: .semibold)).foregroundStyle(appearance.muted)
                .lineLimit(1).minimumScaleFactor(0.7)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Image(systemName: wind.map { $0.lateral >= 0 ? "arrow.left" : "arrow.right" } ?? "wind")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(appearance.secondaryAccent)
                Text(wind.map { metric(abs($0.lateral)) } ?? metric(reading?.speed))
                    .font(.system(size: CGFloat(19 * appearance.scale), weight: .bold, design: .rounded))
                    .foregroundStyle(appearance.secondaryAccent).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                Text("km/h").font(.system(size: 8)).foregroundStyle(appearance.muted).lineLimit(1)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }

    private func footer(_ label: String, _ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(label).font(.system(size: 8, weight: .medium)).foregroundStyle(appearance.muted)
            Text(value).font(.system(size: CGFloat(14 * appearance.scale), weight: .semibold, design: .rounded))
                .foregroundStyle(appearance.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.system(size: 8)).foregroundStyle(appearance.muted)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggleTrip() {
        if gps.recording {
            if let trip = gps.finishTrip() {
                if link.saveTrip(trip) {
                    gps.acknowledgeTrip(trip.id)
                    link.syncTrips()
                    completedTrip = trip
                }
            }
            WKInterfaceDevice.current().play(.success)
        } else {
            if let pending = gps.pendingTrip {
                guard link.saveTrip(pending) else { return }
                gps.acknowledgeTrip(pending.id)
                link.syncTrips()
            }
            gps.startTrip()
            if gps.recording { WKInterfaceDevice.current().play(.start) }
        }
    }
}

private struct LeanIndicator: View {
    let lean: Double?
    let accent: Color
    let secondary: Color
    let line: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: w * 0.1, y: h * 0.8))
                    p.addQuadCurve(to: CGPoint(x: w * 0.9, y: h * 0.8),
                                   control: CGPoint(x: w * 0.5, y: -h * 0.6))
                }.stroke(accent.opacity(lean == nil ? 0.25 : 0.85), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h * 0.7))
                    p.addLine(to: CGPoint(x: w, y: h * 0.7))
                }.stroke(secondary.opacity(lean == nil ? 0.25 : 0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                if let lean, lean.isFinite {
                    ZStack {
                        Capsule().stroke(accent, lineWidth: 1.5).frame(width: 6, height: h * 0.82)
                        Circle().fill(accent).frame(width: 3, height: 3).offset(y: -h * 0.24)
                    }.rotationEffect(.degrees(lean))
                        .position(x: w / 2, y: h * 0.55)
                } else {
                    Circle().stroke(line, lineWidth: 1).frame(width: 4, height: 4)
                        .position(x: w / 2, y: h * 0.7)
                }
            }
        }.accessibilityHidden(true)
    }
}

