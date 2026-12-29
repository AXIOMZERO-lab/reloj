import SwiftUI

struct ChronosSettings: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var weather: MotoWeather
    @State private var confirmReset = false
    @State private var shortcutRefreshRequested = false
    @State private var expanded: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Configuración").font(.headline).foregroundStyle(appearance.ink)
                section("APARIENCIA")
                choice("Paleta", selection: $appearance.palette, options: ChronosPalette.allCases, title: { $0.label })
                HStack {
                    Circle().fill(appearance.accent).frame(width: 13, height: 13)
                    Circle().fill(appearance.secondaryAccent).frame(width: 13, height: 13)
                    Text("AXIORVAN").font(.system(size: 12, weight: .semibold, design: .monospaced))
                    Spacer()
                    Text("68").font(.system(size: CGFloat(24 * appearance.speedScale), weight: .bold, design: .rounded))
                        .monospacedDigit()
                }.foregroundStyle(appearance.ink).padding(7)
                    .background(appearance.surface, in: RoundedRectangle(cornerRadius: 10))
                percent("Tamaño", value: $appearance.scale, limits: 0.85...1.2)
                percent("Velocímetro", value: $appearance.speedScale, limits: 0.8...1.25)
                section("MODO NOCHE")
                choice("Modo", selection: $appearance.night, options: ChronosNight.allCases, title: { $0.label })
                if appearance.night == .automatic {
                    hour("Desde", value: $appearance.nightStart)
                    hour("Hasta", value: $appearance.nightEnd)
                    if appearance.nightStart == appearance.nightEnd {
                        Text("Horario igual: noche todo el día.").font(.caption2).foregroundStyle(appearance.muted)
                    }
                }
                percent("Intensidad del tema", value: $appearance.nightIntensity, limits: 0.55...1)
                section("NAVEGACIÓN")
                choice("Al iniciar", selection: $appearance.launch, options: ChronosModule.allCases, title: { $0.label })
                section("MOTO")
                choice("Rotación", selection: $appearance.rotation, options: [0, 90, 180, 270], title: { "\($0)°" })
                Toggle("Registro auto en Moto", isOn: $appearance.autoRide)
                Text("Detecta movimiento vehicular solo con Moto abierto.").font(.caption2).foregroundStyle(appearance.muted)
                Toggle("Inclinación", isOn: $appearance.showLean)
                Toggle("Viento", isOn: $appearance.showWind)
                Text("Inclinación estimada por GPS.").font(.caption2).foregroundStyle(appearance.muted)
                section("METEOROLOGÍA")
                Toggle("Open-Meteo", isOn: Binding(get: { weather.enabled }, set: {
                    weather.setEnabled($0)
                    if $0 { weather.update(position: gps.position) }
                }))
                Text("Comparte ubicación aproximada con Open-Meteo. Requiere internet.")
                    .font(.caption2).foregroundStyle(appearance.muted)
                if let accuracy = gps.speedAccuracy {
                    Text("Precisión velocidad ± \(metric(accuracy, decimals: 1)) km/h").font(.caption2)
                }
                section("CARÁTULAS Y WIDGETS")
                Text("Carátula → Editar → Complicaciones → AXIORVAN.").font(.caption2).foregroundStyle(appearance.muted)
                section("SIRI Y ATAJOS")
                Button("Actualizar registro de atajos") {
                    ChronosAppShortcuts.updateAppShortcutParameters()
                    shortcutRefreshRequested = true
                }.font(.caption)
                if shortcutRefreshRequested {
                    Text("Registro solicitado.")
                        .font(.caption2).foregroundStyle(appearance.muted)
                }
                Text("Botón Acción → Atajos → Menú AXIORVAN.").font(.caption2).foregroundStyle(appearance.muted)
                Button("Restablecer apariencia", role: .destructive) { confirmReset = true }
                    .font(.caption)
                    .confirmationDialog("Restablecer preferencias visuales", isPresented: $confirmReset) {
                        Button("Restablecer", role: .destructive) { appearance.reset() }
                        Button("Cancelar", role: .cancel) {}
                    }
            }.padding(.horizontal, 4).padding(.bottom, 8)
        }
        .tint(appearance.accent)
        .foregroundStyle(appearance.ink)
        .background(Color.black)
    }

    private func choice<T: Hashable>(_ label: String, selection: Binding<T>, options: [T], title: @escaping (T) -> String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                expanded = expanded == label ? nil : label
            } label: {
                HStack(spacing: 5) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).font(.caption2).foregroundStyle(appearance.muted)
                        Text(title(selection.wrappedValue)).font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(appearance.ink).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: expanded == label ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(appearance.accent)
                }.padding(.horizontal, 9).frame(minHeight: 44).contentShape(Rectangle())
                    .background(appearance.surface, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
            if expanded == label {
                ForEach(options, id: \.self) { option in
                    Button {
                        selection.wrappedValue = option
                        expanded = nil
                    } label: {
                        HStack {
                            if let palette = option as? ChronosPalette {
                                Circle().fill(palette.primary).frame(width: 10, height: 10)
                                Circle().fill(palette.secondary).frame(width: 10, height: 10)
                            }
                            Text(title(option)).font(.system(size: 13)).lineLimit(2)
                            Spacer(minLength: 0)
                            if option == selection.wrappedValue { Image(systemName: "checkmark").foregroundStyle(appearance.secondaryAccent) }
                        }.padding(.horizontal, 9).frame(minHeight: 44).contentShape(Rectangle())
                        .background(appearance.surface, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func percent(_ label: String, value: Binding<Double>, limits: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption2).foregroundStyle(appearance.muted)
            HStack {
                Button { value.wrappedValue = max(limits.lowerBound, (value.wrappedValue * 100 - 5).rounded() / 100) } label: {
                    Image(systemName: "minus").frame(width: 42, height: 42).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(value.wrappedValue <= limits.lowerBound)
                    .accessibilityLabel(label + ": reducir")
                Spacer(minLength: 0)
                Text("\(Int((value.wrappedValue * 100).rounded()))%").font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                Spacer(minLength: 0)
                Button { value.wrappedValue = min(limits.upperBound, (value.wrappedValue * 100 + 5).rounded() / 100) } label: {
                    Image(systemName: "plus").frame(width: 42, height: 42).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(value.wrappedValue >= limits.upperBound)
                    .accessibilityLabel(label + ": aumentar")
            }.padding(.horizontal, 4).background(appearance.surface, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func hour(_ label: String, value: Binding<Int>) -> some View {
        HStack(spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(appearance.muted)
            Spacer(minLength: 0)
            Button { value.wrappedValue = (value.wrappedValue + 23) % 24 } label: {
                Image(systemName: "minus").frame(width: 36, height: 42).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(label + ": una hora menos")
            Text(String(format: "%02d:00", value.wrappedValue)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
            Button { value.wrappedValue = (value.wrappedValue + 1) % 24 } label: {
                Image(systemName: "plus").frame(width: 36, height: 42).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(label + ": una hora más")
        }
    }

    private func section(_ label: String) -> some View {
        Text(label).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(appearance.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
