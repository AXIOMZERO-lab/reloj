import SwiftUI
import CoreLocation

struct AtlasPage: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    @State private var center = AtlasPoint(latitude: 4.1, longitude: -73.5)
    @State private var zoom = 14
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
        VStack(spacing: 3) {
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
                            let colors: [Color] = [.orange, .yellow, .gray, .gray.opacity(0.75), .gray.opacity(0.5)]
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
                    .background(appearance.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .gesture(DragGesture(minimumDistance: 5).onChanged { v in
                        if dragOrigin == nil { dragOrigin = center; follow = false }
                        guard let start = dragOrigin else { return }
                        let units = 2 * radius / Double(max(1, min(geo.size.width, geo.size.height)))
                        center = AtlasPoint(x: min(AtlasPoint.world, max(0, start.x - Double(v.translation.width)*units)),
                                            y: min(AtlasPoint.world, max(0, start.y - Double(v.translation.height)*units)))
                    }.onEnded { _ in dragOrigin = nil })
                    .overlay(alignment: .topLeading) {
                        Text("N ↑").font(.system(size: 10, weight: .bold)).padding(5)
                    }
                    .overlay(alignment: .bottomLeading) {
                        let lat = atan(sinh(Double.pi * (1 - 2 * center.y / AtlasPoint.world)))
                        let meters = 2 * radius * 36 / Double(max(1, min(geo.size.width, geo.size.height))) *
                            (40_075_016.7 / AtlasPoint.world) * cos(lat)
                        VStack(alignment: .leading, spacing: 2) {
                            Rectangle().fill(appearance.ink).frame(width: 36, height: 2)
                            Text("≈ " + (meters >= 1000 ? metric(meters / 1000, decimals: 1) + " km" : metric(meters) + " m"))
                                .font(.system(size: 8, weight: .medium)).foregroundStyle(appearance.ink)
                        }.padding(4).background(appearance.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: 5)).padding(3)
                    }
                    .accessibilityLabel("Mapa vial local")
                }
                HStack {
                    Button { zoom = max(11, zoom-1) } label: { Image(systemName: "minus.magnifyingglass") }.disabled(zoom == 11)
                    Button { follow = true; if let location { center = location } } label: {
                        Image(systemName: follow ? "location.fill" : "location")
                    }.foregroundStyle(appearance.secondaryAccent)
                    Button { zoom = min(17, zoom+1) } label: { Image(systemName: "plus.magnifyingglass") }.disabled(zoom == 17)
                }.buttonStyle(.bordered).controlSize(.mini)
                Text(loading ? "Cargando mapa…" : message == "Mapa offline" ? (gps.goodSignal ? "Offline · GPS listo" : "Offline · esperando GPS") : message).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 3) {
                    Text("© OpenStreetMap contributors").font(.system(size: 8)).foregroundStyle(appearance.muted)
                    Spacer(minLength: 1)
                    Button { confirmMapRemoval = true } label: {
                        Image(systemName: "trash").font(.system(size: 11))
                    }.buttonStyle(.plain).foregroundStyle(appearance.muted)
                        .disabled(link.atlasBusy).accessibilityLabel("Eliminar mapa del reloj")
                }
            } else {
                Image(systemName: "map").font(.largeTitle).foregroundStyle(appearance.secondaryAccent)
                Text("Mapa sin descargar").font(.headline)
                Text("Importa Colombia.atlas en CHRONOS del iPhone y envíalo al reloj.").font(.caption2).multilineTextAlignment(.center)
                Text(link.atlasStatus).font(.caption2).foregroundStyle(appearance.muted)
            }
            if !link.atlasBusy && link.atlasHasPartial {
                Button("Borrar descarga parcial", role: .destructive) { confirmPartial = true }
                    .font(.system(size: 10)).buttonStyle(.plain)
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
}
