import SwiftUI

@main
struct MorphApp: App {
    @StateObject private var link = MorphLink()
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("MORPH").font(.system(size: 34, weight: .heavy, design: .rounded))
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            MorphFace(preferences: link.preferences, date: context.date)
                                .frame(width: 200, height: 240)
                                .padding(12).background(Color.black, in: RoundedRectangle(cornerRadius: 42))
                                .overlay(RoundedRectangle(cornerRadius: 42).strokeBorder(Color.gray.opacity(0.45), lineWidth: 3))
                                .frame(maxWidth: .infinity)
                        }
                        Text("Vista previa · los sensores se muestran en el reloj").font(.caption).foregroundStyle(.secondary)
                        Text("Carátula").font(.headline)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                            ForEach(FaceStyle.allCases) { style in
                                Button { link.update { $0.style = style } } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Image(systemName: icon(style)).font(.title2)
                                        Text(style.label).font(.headline)
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                                        .background(link.preferences.style == style ? link.preferences.palette.primary.opacity(0.22) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                                }.buttonStyle(.plain)
                            }
                        }
                        Text("Paleta").font(.headline)
                        HStack {
                            ForEach(FacePalette.allCases) { palette in
                                Button { link.update { $0.palette = palette } } label: {
                                    Circle().fill(palette.primary).frame(width: 34, height: 34)
                                        .overlay(Circle().strokeBorder(Color.white, lineWidth: link.preferences.palette == palette ? 3 : 0))
                                        .frame(maxWidth: .infinity)
                                }.buttonStyle(.plain).accessibilityLabel(palette.label)
                            }
                        }
                        Text(link.preferences.palette.label).font(.caption).foregroundStyle(.secondary)
                        Toggle("Mostrar segundos", isOn: Binding(get: { link.preferences.showSeconds }, set: { value in link.update { $0.showSeconds = value } }))
                        Toggle("Formato 24 horas", isOn: Binding(get: { link.preferences.use24Hour }, set: { value in link.update { $0.use24Hour = value } }))
                        Button { link.sync() } label: {
                            Label("Sincronizar diseño", systemImage: "applewatch").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                        Text(link.status).font(.caption).foregroundStyle(.secondary)
                        Text("En el reloj: Ajustes → General → Volver al reloj → MORPH. Elige el tiempo de permanencia más largo disponible. MORPH es una app, no una carátula del sistema.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(20)
                }.navigationTitle("Estudio de carátulas").navigationBarTitleDisplayMode(.inline)
            }.preferredColorScheme(.dark).tint(link.preferences.palette.primary)
        }
    }

    private func icon(_ style: FaceStyle) -> String {
        switch style {
        case .orbital: return "circle.hexagongrid"
        case .pulse: return "waveform.path"
        case .monolith: return "rectangle.split.2x1"
        case .kinetic: return "clock"
        }
    }
}
