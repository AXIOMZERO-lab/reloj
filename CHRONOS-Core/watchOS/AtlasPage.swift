import SwiftUI
import CoreLocation

struct AtlasPage: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    @State private var center = AtlasPoint(latitude: 4.1, longitude: -73.5)
    let onHome: () -> Void
    let onSettings: () -> Void
    @State private var zoom = 14.0
    @FocusState private var crownFocused: Bool
    @State private var storage = false
    @State private var openSettingsAfterStorage = false
    @State private var follow = true
    @State private var roads = [AtlasRoad]()
    @State private var message = "Esperando GPS"
    @State private var dragOrigin: AtlasPoint?
    @State private var loading = false
    @State private var confirmMapRemoval = false
    @State private var confirmPartial = false
    private var radius: Double { AtlasPoint.world / pow(2, Double(zoom)) * 0.65 }
    private var location: AtlasPoint? {
        guard let p = gps.position, gps.goodSignal else { return nil }
        return AtlasPoint(latitude: p.coordinate.latitude, longitude: p.coordinate.longitude)
    }
    private var requestKey: String {
        let step = radius / 4
        return "\(Int(center.x/step)):\(Int(center.y/step)):\(zoom):\(link.atlasRevision)"
    }
    var body: some View {
        Group {
            if AtlasStore.installed {
                GeometryReader { geo in
                    Canvas { ctx, size in
                        let factor = Double(min(size.width, size.height)) / (2 * radius)
                        func point(_ p: AtlasPoint) -> CGPoint {
                            CGPoint(x: Double(size.width)/2 + (p.x-center.x)*factor,
                                    y: Double(size.height)/2 + (p.y-center.y)*factor)
                        }
                        for kind in (1...5).reversed() {
                            var path = Path()
                            for road in roads where road.kind == kind {
                                path.move(to: point(road.a)); path.addLine(to: point(road.b))
                            }
                            let colors: [Color] = [appearance.accent, appearance.secondaryAccent, Color(white: 0.60), Color(white: 0.43), Color(white: 0.30)]
                            let color = appearance.isNight ? appearance.accent.opacity(kind < 3 ? 0.85 : 0.35) : colors[kind-1]
                            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: kind < 3 ? 1.8 : 0.8, lineCap: .round))
                        }
                        if let waypoint = gps.waypoint {
                            let p = point(AtlasPoint(latitude: waypoint.latitude, longitude: waypoint.longitude))
                            ctx.fill(Path(ellipseIn: CGRect(x:p.x-4,y:p.y-4,width:8,height:8)), with: .color(.orange))
                            ctx.stroke(Path(ellipseIn: CGRect(x:p.x-6,y:p.y-6,width:12,height:12)), with: .color(.orange), lineWidth: 1)
                        }
                        if let location {
                            let p = point(location)
                            ctx.fill(Path(ellipseIn: CGRect(x:p.x-5,y:p.y-5,width:10,height:10)), with: .color(appearance.secondaryAccent))
                            ctx.stroke(Path(ellipseIn: CGRect(x:p.x-7,y:p.y-7,width:14,height:14)), with: .color(.white), lineWidth: 1)
                        }
                    }
                    .accessibilityLabel("Mapa vial local")
                    .background(appearance.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .gesture(DragGesture(minimumDistance: 5).onChanged { v in
                        if dragOrigin == nil { dragOrigin = center; follow = false }
                        guard let start = dragOrigin else { return }
                        let units = 2 * radius / Double(max(1, min(geo.size.width, geo.size.height)))
                        center = AtlasPoint(x: min(AtlasPoint.world, max(0, start.x - Double(v.translation.width)*units)),
                                            y: min(AtlasPoint.world, max(0, start.y - Double(v.translation.height)*units)))
                    }.onEnded { _ in dragOrigin = nil })
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 4) {
                            control("chevron.left", label: "Menú principal", action: onHome)
                            Spacer(minLength: 0)
                            Text("N ↑").font(.system(size: 11, weight: .bold))
                                .padding(5).background(appearance.surface.opacity(0.92), in: Capsule())
                            control("ellipsis", label: "Opciones de Atlas") { storage = true }
                        }.padding(3)
                    }
                    .overlay(alignment: .bottomLeading) {
                        let lat = atan(sinh(Double.pi * (1 - 2 * center.y / AtlasPoint.world)))
                        let meters = 2 * radius * 36 / Double(max(1, min(geo.size.width, geo.size.height))) *
                            (40_075_016.7 / AtlasPoint.world) * cos(lat)
                        VStack(alignment: .leading, spacing: 2) {
                            Rectangle().fill(appearance.ink).frame(width: 36, height: 2)
                            Text("≈ " + (meters >= 1000 ? metric(meters / 1000, decimals: 1) + " km" : metric(meters) + " m"))
                                .font(.system(size: 8, weight: .medium)).foregroundStyle(appearance.ink)
                        }.padding(4).background(appearance.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 5)).padding(.leading, 5).padding(.bottom, 47)
                    }
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 2) {
                            HStack(spacing: 4) {
                                control("minus", label: "Alejar mapa", disabled: zoom <= 11) { zoom = max(11, zoom - 1); crownFocused = true }
                                Spacer(minLength: 0)
                                control(follow ? "location.fill" : "location", label: "Centrar en GPS") {
                                    follow = true; if let location { center = location }; crownFocused = true
                                }
                                Spacer(minLength: 0)
                                control("plus", label: "Acercar mapa", disabled: zoom >= 17) { zoom = min(17, zoom + 1); crownFocused = true }
                            }
                            Text("© OpenStreetMap contributors").font(.system(size: 9))
                                .foregroundStyle(appearance.ink)
                                .padding(.horizontal, 4).background(appearance.surface.opacity(0.9), in: Capsule())
                        }.padding(3)
                    }
                    .overlay(alignment: .top) {
                        Text(loading ? "Cargando…" : message == "Mapa offline" ? (gps.goodSignal ? "OFFLINE · GPS" : "OFFLINE · SIN GPS") : message)
                            .font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.65)
                            .foregroundStyle(appearance.ink)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(appearance.surface.opacity(0.92), in: Capsule())
                            .padding(.top, 49)
                            .allowsHitTesting(false)
                    }
                    .focusable(true)
                    .focused($crownFocused)
                    .digitalCrownRotation($zoom, from: 11.0, through: 17.0, by: 0.5, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                    .onAppear { crownFocused = true }
                }
            } else {
                VStack(spacing: 8) {
                    HStack {
                        control("chevron.left", label: "Menú principal", action: onHome)
                        Spacer()
                        Text("Atlas").font(.headline)
                        Spacer()
                        control("ellipsis", label: "Opciones de Atlas") { storage = true }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "map").font(.largeTitle).foregroundStyle(appearance.secondaryAccent)
                    Text("Mapa sin descargar").font(.headline)
                    Text("Importa Colombia.atlas en AXIORVAN del iPhone y envíalo al reloj.").font(.caption2).multilineTextAlignment(.center)
                    Text(link.atlasStatus).font(.caption2).foregroundStyle(appearance.muted)
                    Spacer(minLength: 0)
                }
            }
        }
        .foregroundStyle(appearance.ink)
        .sheet(isPresented: $storage, onDismiss: {
            if openSettingsAfterStorage { openSettingsAfterStorage = false; onSettings() }
            else { crownFocused = AtlasStore.installed }
        }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Atlas").font(.headline)
                    Text(AtlasStore.installed ? "Mapa local · " + AtlasStore.size : "Sin mapa local").font(.caption)
                    Text(link.atlasStatus).font(.caption2).foregroundStyle(appearance.muted)
                    Button("Configuración") { openSettingsAfterStorage = true; storage = false }
                        .disabled(gps.recording || (gps.speed ?? 0) > 3)
                    if AtlasStore.installed {
                        Button("Eliminar mapa", role: .destructive) { confirmMapRemoval = true }
                            .disabled(link.atlasBusy)
                    }
                    if link.atlasHasPartial {
                        Button("Borrar descarga parcial", role: .destructive) { confirmPartial = true }
                            .disabled(link.atlasBusy)
                    }
                    Button("Cerrar") { storage = false }
                }
            }
            .alert("¿Borrar descarga parcial?", isPresented: $confirmPartial) {
                Button("Eliminar", role: .destructive) { link.clearPartialAtlas() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("El envío deberá reiniciarse. No se elimina el mapa instalado.") }
            .alert("¿Eliminar mapa?", isPresented: $confirmMapRemoval) {
                Button("Eliminar", role: .destructive) { link.removeLocalAtlas() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Libera " + AtlasStore.size + " del reloj. Los viajes no se borran.") }
        }
        .onAppear { if let location { center = location } }
        .onChange(of: location) { _, value in if follow, let value { center = value } }
        .task(id: requestKey) {
            guard AtlasStore.installed else { roads = []; loading = false; return }
            loading = true
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            guard !Task.isCancelled else { return }
            let c = center, r = radius * 2, k = zoom <= 11 ? 2 : zoom <= 13 ? 3 : 5
            let work = Task.detached(priority: .utility) { try AtlasStore.roads(center: c, radius: r, kind: k) }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
                guard !Task.isCancelled else { return }
                roads = result
                message = result.isEmpty ? "Sin vías en esta zona" : result.count >= 9001 ? "Acerca para ver más vías" : "Mapa offline"
            } catch {
                guard !Task.isCancelled else { return }
                roads = []; message = "Error de lectura"
            }
            loading = false
        }
    }

    private func control(_ icon: String, label: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(disabled ? appearance.muted : appearance.secondaryAccent)
                .frame(width: 42, height: 42)
                .background(appearance.surface.opacity(0.94), in: Circle())
                .overlay(Circle().strokeBorder(appearance.line, lineWidth: 1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(disabled).accessibilityLabel(label)
    }
}
