import SwiftUI

struct ChronosSettings: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var weather: MotoWeather
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    @State private var shortcutRefreshRequested = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Configuración").font(.headline).foregroundStyle(appearance.ink)
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                        .buttonStyle(.plain).foregroundStyle(appearance.accent).accessibilityLabel("Cerrar")
                }
                section("APARIENCIA")
                Picker("Paleta", selection: $appearance.palette) {
                    ForEach(ChronosPalette.allCases) { item in
                        HStack {
                            Circle().fill(item.primary).frame(width: 8, height: 8)
                            Text(item.label)
                        }.tag(item)
                    }
                }
                HStack {
                    Circle().fill(appearance.accent).frame(width: 13, height: 13)
                    Circle().fill(appearance.secondaryAccent).frame(width: 13, height: 13)
                    Text("CHRONOS").font(.system(size: 12, weight: .semibold, design: .monospaced))
                    Spacer()
                    Text("68").font(.system(size: CGFloat(24 * appearance.speedScale), weight: .bold, design: .rounded))
                        .monospacedDigit()
                }.foregroundStyle(appearance.ink).padding(7)
                    .background(appearance.surface, in: RoundedRectangle(cornerRadius: 10))
                Text("Tamaño · \(Int((appearance.scale * 100).rounded())) %").font(.caption)
                Slider(value: $appearance.scale, in: 0.85...1.2, step: 0.05)
                    .accessibilityLabel("Tamaño de instrumentos")
                Text("Velocímetro · \(Int((appearance.speedScale * 100).rounded())) %").font(.caption)
                Slider(value: $appearance.speedScale, in: 0.8...1.25, step: 0.05)
                    .accessibilityLabel("Tamaño del velocímetro")
                Text("Vista previa ilustrativa").font(.caption2).foregroundStyle(appearance.muted)
                section("MODO NOCHE")
                Picker("Apariencia", selection: $appearance.night) {
                    ForEach(ChronosNight.allCases) { Text($0.label).tag($0) }
                }
                if appearance.night == .automatic {
                    Picker("Desde", selection: $appearance.nightStart) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                    Picker("Hasta", selection: $appearance.nightEnd) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                    if appearance.nightStart == appearance.nightEnd {
                        Text("Horario igual: noche todo el día.").font(.caption2).foregroundStyle(appearance.muted)
                    }
                }
                Text("Intensidad nocturna · \(Int((appearance.nightIntensity * 100).rounded())) %").font(.caption)
                Slider(value: $appearance.nightIntensity, in: 0.55...1, step: 0.05)
                    .accessibilityLabel("Intensidad de colores nocturnos")
                Text("Ajusta los colores de CHRONOS, no el brillo del sistema.").font(.caption2).foregroundStyle(appearance.muted)
                section("NAVEGACIÓN")
                Picker("Al iniciar", selection: $appearance.launch) {
                    ForEach(ChronosModule.allCases) { Text($0.label).tag($0) }
                }
                section("MOTO")
                Picker("Rotación", selection: $appearance.rotation) {
                    ForEach([0, 90, 180, 270], id: \.self) { Text("\($0)°").tag($0) }
                }
                Toggle("Inclinación", isOn: $appearance.showLean)
                Toggle("Viento", isOn: $appearance.showWind)
                Text("La inclinación es una estimación GPS; no mide el ángulo real de la moto.").font(.caption2).foregroundStyle(appearance.muted)
                section("METEOROLOGÍA")
                Toggle("Open-Meteo", isOn: Binding(get: { weather.enabled }, set: {
                    weather.setEnabled($0)
                    if $0 { weather.update(position: gps.position) }
                }))
                Text("Opcional. Envía ubicación aproximada con tu autorización para consultar el tiempo. Datos modelados, no mediciones locales.")
                    .font(.caption2).foregroundStyle(appearance.muted)
                if let accuracy = gps.speedAccuracy {
                    Text("Precisión velocidad ± \(metric(accuracy, decimals: 1)) km/h").font(.caption2)
                }
                section("CARÁTULAS Y WIDGETS")
                Text("En la carátula oficial, mantén pulsado → Editar → Complicaciones → CHRONOS. Elige Moto, Explorer, Bitácora o Entorno. También están en la pila inteligente.")
                    .font(.caption2).foregroundStyle(appearance.muted)
                Text("Abren el módulo; no inician ni finalizan viajes automáticamente.").font(.caption2).foregroundStyle(appearance.muted)
                section("SIRI Y ATAJOS")
                Button("Actualizar registro de atajos") {
                    ChronosAppShortcuts.updateAppShortcutParameters()
                    shortcutRefreshRequested = true
                }.font(.caption)
                if shortcutRefreshRequested {
                    Text("Registro solicitado. Abre Atajos y busca CHRONOS.")
                        .font(.caption2).foregroundStyle(appearance.muted)
                }
                Text("En Atajos del reloj, busca CHRONOS. Asigna «Menú CHRONOS» o «Abrir Moto» al botón de acción si aparece disponible.")
                    .font(.caption2).foregroundStyle(appearance.muted)
                Text("Frases: «Modo Moto de CHRONOS», «Modo nocturno de CHRONOS». No modifican los registros; si hay viaje activo, se conserva Moto.")
                    .font(.caption2).foregroundStyle(appearance.muted)
                Button("Restablecer apariencia", role: .destructive) { confirmReset = true }
                    .font(.caption)
                    .confirmationDialog("Restablecer preferencias visuales", isPresented: $confirmReset) {
                        Button("Restablecer", role: .destructive) { appearance.reset() }
                        Button("Cancelar", role: .cancel) {}
                    }
                Text("Los recorridos y el permiso meteorológico se conservan.").font(.caption2).foregroundStyle(appearance.muted)
            }.padding(.horizontal, 4).padding(.bottom, 8)
        }
        .tint(appearance.accent)
        .foregroundStyle(appearance.ink)
        .background(Color.black)
    }

    private func section(_ label: String) -> some View {
        Text(label).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(appearance.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
