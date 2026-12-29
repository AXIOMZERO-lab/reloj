import SwiftUI
import Combine

struct ChronosShell: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    @ObservedObject var weather: MotoWeather
    @State private var selected: ChronosModule = .home
    @State private var initialized = false
    @State private var settings = false
    @Environment(\.scenePhase) private var phase

    private var locked: Bool { gps.recording || (gps.speed ?? 0) > 3 }

    var body: some View {
        Group {
            switch selected {
            case .home:
                HomePage(gps: gps, link: link, onSelect: { selected = $0 }, onSettings: { settings = true })
            case .moto:
                MotoPage(gps: gps, link: link, weather: weather, onHome: { selected = .home }, onSettings: { settings = true })
            case .explorer:
                moduleFrame(.explorer) { ExplorerPage(gps: gps) }
            case .log:
                moduleFrame(.log) { LogPage(gps: gps, link: link) }
            case .atlas:
                AtlasPage(gps: gps, link: link, onHome: { selected = .home }, onSettings: { settings = true })
            case .environment:
                moduleFrame(.environment) { EnvironmentPage(gps: gps, weather: weather, onSettings: { settings = true }) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .tint(appearance.accent)
        .onAppear {
            if !initialized {
                initialized = true
                selected = gps.recording ? .moto : appearance.launch
            }
            applyShortcut()
            updateSensorDemand()
        }
        .onChange(of: selected) { _, _ in updateSensorDemand() }
        .onChange(of: appearance.autoRide) { _, _ in updateSensorDemand() }
        .onChange(of: settings) { _, _ in updateSensorDemand() }
        .onOpenURL { url in
            guard let command = ShortcutCommand.fromWidgetURL(url) else { return }
            ChronosIntentMailbox.submit(command)
            applyShortcut()
        }
        .onReceive(NotificationCenter.default.publisher(for: ChronosIntentMailbox.received)) { _ in
            applyShortcut()
        }
        .onChange(of: phase) { _, next in
            if next == .active { applyShortcut() }
        }
        .sheet(isPresented: $settings) {
            ChronosSettings(gps: gps, weather: weather).environmentObject(appearance)
        }
    }

    private func updateSensorDemand() {
        gps.setAutoArmed(selected == .moto && appearance.autoRide && !settings)
        gps.setDemand(precision: selected == .moto || selected == .explorer || selected == .atlas,
                      heading: selected == .explorer)
    }

    @MainActor private func applyShortcut() {
        guard let request = ChronosIntentMailbox.consume() else { return }
        if !initialized {
            initialized = true
            selected = gps.recording ? .moto : appearance.launch
        }
        let decision = ShortcutDecision.resolve(request.command, recording: gps.recording, moving: (gps.speed ?? 0) > 3)
        if let mode = decision.appearance, let night = ChronosNight(rawValue: mode) {
            appearance.night = night
            appearance.refresh()
        }
        if let value = decision.destination, let module = ChronosModule(rawValue: value) {
            settings = false
            selected = module
        }
    }

    private func moduleFrame<Content: View>(_ module: ChronosModule, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 4) {
            HStack {
                Button {
                    selected = .home
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 36).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Menú principal")
                    .foregroundStyle(appearance.moduleColor(module))
                Text(module.label).font(.system(size: 16, weight: .semibold)).foregroundStyle(appearance.ink)
                Spacer(minLength: 1)
                Button { settings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 13, weight: .medium)).frame(width: 40, height: 36).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(appearance.muted).disabled(locked).accessibilityLabel("Configuración")
            }
            content()
        }.padding(.horizontal, 3).foregroundStyle(appearance.ink)
    }
}

private struct HomePage: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    let onSelect: (ChronosModule) -> Void
    let onSettings: () -> Void

    var body: some View {
        GeometryReader { geo in
            let rowHeight = max(44, min(62, (geo.size.height - 117) / 2))
            if geo.size.height >= 196 {
                menu(rowHeight: rowHeight)
            } else {
                ScrollView { menu(rowHeight: 44) }
            }
        }
    }

    private func menu(rowHeight: CGFloat) -> some View {
        VStack(spacing: 4) {
            HStack {
                Image(systemName: "location.north.circle").font(.system(size: 19, weight: .semibold)).foregroundStyle(appearance.accent)
                Text("AXIORVAN").font(.system(size: 17, weight: .heavy, design: .rounded)).tracking(0.8)
                    .foregroundStyle(appearance.ink).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 1)
                Button(action: onSettings) {
                    Image(systemName: "gearshape").font(.system(size: 17, weight: .medium))
                        .frame(width: 42, height: 36).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(appearance.accent)
                    .disabled(gps.recording || (gps.speed ?? 0) > 3).accessibilityLabel("Configuración")
            }
            tiles(rowHeight: rowHeight)
            HStack(spacing: 4) {
                Circle().fill(gps.goodSignal ? appearance.secondaryAccent : appearance.muted).frame(width: 6, height: 6)
                Text(gps.quality).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Image(systemName: link.reachable ? "iphone" : "iphone.slash")
                    .font(.system(size: 11)).accessibilityLabel(link.status)
                if appearance.isNight { Image(systemName: "moon.fill").font(.system(size: 10)).accessibilityLabel("Modo noche") }
            }.foregroundStyle(appearance.muted)
        }.padding(.horizontal, 3)
    }

    private func tiles(rowHeight: CGFloat) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                tile(.moto, height: rowHeight)
                tile(.explorer, height: rowHeight)
            }
            HStack(spacing: 5) {
                tile(.log, height: rowHeight)
                tile(.environment, height: rowHeight)
            }
            tile(.atlas, height: 44, horizontal: true)
        }
    }

    private func tile(_ module: ChronosModule, height: CGFloat, horizontal: Bool = false) -> some View {
        Button { onSelect(module) } label: {
            let color = appearance.moduleColor(module)
            Group {
                if horizontal {
                    HStack(spacing: 8) {
                        Image(systemName: module.icon).font(.system(size: 21, weight: .medium)).foregroundStyle(color)
                        Text(module.label).font(.system(size: CGFloat(15 * appearance.scale), weight: .semibold))
                            .foregroundStyle(appearance.ink)
                        Spacer(minLength: 1)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Image(systemName: module.icon).font(.system(size: CGFloat(20 * appearance.scale), weight: .medium))
                            .foregroundStyle(color)
                        Text(module.label).font(.system(size: CGFloat(13 * appearance.scale), weight: .semibold))
                            .foregroundStyle(appearance.ink)
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(appearance.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topLeading) {
                Capsule().fill(color).frame(width: 18, height: 2).padding(.leading, 9).padding(.top, 3)
            }
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(0.35), lineWidth: 1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

private struct EnvironmentPage: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var weather: MotoWeather
    let onSettings: () -> Void

    private var reading: MotoWeather.Reading? { weather.validReading(for: gps.position) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let reading {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(metric(reading.temperature, decimals: 1))
                            .font(.system(size: CGFloat(38 * appearance.scale), weight: .bold, design: .rounded)).monospacedDigit()
                        Text("°C").font(.caption)
                    }.foregroundStyle(appearance.ink)
                    Text("Temperatura estimada").font(.caption2).foregroundStyle(appearance.muted)
                    Divider()
                    item("wind", "Viento", metric(reading.speed) + " km/h")
                    item("location.north", "Desde", metric(reading.direction) + "°")
                    item("wind", "Ráfagas est.", metric(reading.gust) + " km/h")
                    item("cloud.rain", "Precipitación", metric(reading.precipitation, decimals: 1) + " mm")
                    Text("Open-Meteo · " + reading.date.formatted(date: .omitted, time: .shortened))
                        .font(.caption2).foregroundStyle(appearance.muted)
                    
                } else {
                    Image(systemName: "cloud.sun").font(.title).foregroundStyle(appearance.moduleColor(.environment))
                    Text(weather.enabled ? "Sin dato meteorológico vigente" : "Meteorología desactivada").font(.caption)
                    if weather.enabled {
                        Text(weather.status).font(.caption2).foregroundStyle(appearance.muted)
                        Button("Actualizar") { weather.update(position: gps.position, force: true) }.buttonStyle(.bordered)
                    } else {
                        Button("Configurar") { onSettings() }.buttonStyle(.bordered)
                    }
                }
                Divider()
                item("barometer", "Presión del reloj", metric(gps.pressure) + " hPa")
                item("mountain.2", "Altitud", metric(gps.altitude) + " m")
                Text(gps.altitudeSource).font(.caption2).foregroundStyle(appearance.muted)
            }.padding(.horizontal, 3)
        }
    }

    private func item(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(appearance.moduleColor(.environment)).frame(width: 18)
            Text(label).font(.caption2).foregroundStyle(appearance.muted)
            Spacer(minLength: 1)
            Text(value).font(.system(size: CGFloat(14 * appearance.scale), weight: .semibold, design: .rounded))
                .foregroundStyle(appearance.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}
