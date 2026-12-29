import SwiftUI
import CoreLocation
import WatchKit

struct AtlasPage: View {
    @EnvironmentObject private var appearance: ChronosAppearance
    @ObservedObject var gps: GPS
    @ObservedObject var link: PhoneLink
    @State private var center = AtlasPoint(latitude: 4.1, longitude: -73.5)
    let onHome: () -> Void
    let onSettings: () -> Void
    @State private var zoom = 14.0
    @AppStorage("atlas.layer.watch") private var layer: AtlasLayer = .streets
    @State private var labels = [AtlasPlace]()
    @State private var raster = AtlasRasterResult()
    @State private var features = [AtlasFeature]()
    @State private var guiding = false
    @State private var routeMatch: AtlasGuideMatch?
    @State private var offSamples = 0
    @State private var alerted = false
    @State private var notifiedTurns = Set<Int>()
    @State private var selected: AtlasPlace?
    @State private var searchOpen = false
    @State private var layerOpen = false
    @State private var confirmPlacesRemoval = false
    @State private var showLegend = false
    @State private var removeRaster: AtlasPackage?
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
        return "\(Int(center.x/step)):\(Int(center.y/step)):\(zoom):\(link.atlasRevision):\(layer.rawValue)"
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
                        AtlasRaster.paint(raster.tiles, in: ctx, point: point, factor: factor)
                        let night = appearance.isNight || layer == .night
                        if layer.raster == nil { AtlasCartography.features(features, in: ctx, point: point, night: night) }
                        AtlasCartography.roads(roads, in: ctx, point: point, night: night, driving: layer == .driving)
                        AtlasLabelPainter.draw(labels, in: ctx, size: size, ink: appearance.ink, point: point)
                        AtlasGuidePainter.draw(link.guide, in: ctx, point: point, color: appearance.secondaryAccent)
                        if let selected {
                            let p = point(selected.point)
                            ctx.fill(Path(ellipseIn: CGRect(x:p.x-5,y:p.y-5,width:10,height:10)), with: .color(.orange))
                            ctx.stroke(Path(ellipseIn: CGRect(x:p.x-8,y:p.y-8,width:16,height:16)), with: .color(.orange), lineWidth: 2)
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
                    .background(AtlasCartography.background(night: appearance.isNight || layer == .night))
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
                            control("square.3.layers.3d", label: "Capas") { layerOpen = true }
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
                                control("minus", label: "Alejar mapa", disabled: zoom <= 8) { zoom = max(8, zoom - 1); crownFocused = true }
                                Spacer(minLength: 0)
                                control(follow ? "location.fill" : "location", label: "Centrar en GPS") {
                                    follow = true; if let location { center = location }; crownFocused = true
                                }
                                Spacer(minLength: 0)
                                control("plus", label: "Acercar mapa", disabled: zoom >= 18) { zoom = min(18, zoom + 1); crownFocused = true }
                            }
                            Text(raster.attribution.isEmpty ? "© OpenStreetMap contributors" : "© OSM · " + raster.attribution).font(.system(size: 8)).lineLimit(1).minimumScaleFactor(0.6)
                                .foregroundStyle(appearance.ink)
                                .padding(.horizontal, 4).background(appearance.surface.opacity(0.9), in: Capsule())
                        }.padding(3)
                    }
                    .overlay(alignment: .top) {
                        if guiding {
                            Text(routeStatus)
                                .font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                                .padding(5).background(appearance.surface.opacity(0.94), in: Capsule())
                                .padding(.top, 49).allowsHitTesting(false)
                        } else if loading || (message != "Mapa offline" && message != "Esperando GPS") {
                            Text(loading ? "Cargando…" : message)
                                .font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.65)
                                .foregroundStyle(appearance.ink)
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .background(appearance.surface.opacity(0.92), in: Capsule())
                                .padding(.top, 49)
                                .allowsHitTesting(false)
                        }
                    }
                    .focusable(true)
                    .focused($crownFocused)
                    .digitalCrownRotation($zoom, from: 8.0, through: 18.0, by: 0.5, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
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
                    if AtlasStore.installed(.places) {
                        Text("Calles y lugares · " + AtlasStore.size(.places)).font(.caption2)
                        Button("Eliminar calles y lugares", role: .destructive) { confirmPlacesRemoval = true }.disabled(link.atlasBusy)
                    } else { Text("Importa Colombia.places para ver nombres y buscar.").font(.caption2) }
                    ForEach(AtlasPackage.rasterPackages, id: \.rawValue) { item in
                        if AtlasStore.installed(item) {
                            Text(item.title + " · " + AtlasStore.size(item)).font(.caption2)
                            Button("Eliminar " + item.title.lowercased(), role: .destructive) { removeRaster = item }.disabled(link.atlasBusy)
                        }
                    }
                    if !raster.attribution.isEmpty { Text(raster.attribution).font(.caption2) }
                    if let guide = link.guide {
                        Text(guide.name).font(.caption)
                        Button(guiding ? "Detener seguimiento" : "Seguir ruta") {
                            guiding.toggle(); offSamples = 0; alerted = false; routeMatch = nil; notifiedTurns.removeAll()
                            if guiding { follow = true; if let location { center = location }; updateRoute() }
                            storage = false
                        }
                        Button("Quitar ruta", role: .destructive) { guiding = false; link.clearGuide() }
                    }
                    Button(showLegend ? "Ocultar leyenda" : "Leyenda") { showLegend.toggle() }
                    if showLegend { AtlasMapLegend() }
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
            .alert("¿Eliminar capa?", isPresented: Binding(get: { removeRaster != nil }, set: { if !$0 { removeRaster = nil } })) {
                Button("Eliminar", role: .destructive) { if let item = removeRaster { link.removeLocalAtlas(item) }; removeRaster = nil }
                Button("Cancelar", role: .cancel) { removeRaster = nil }
            }
            .alert("¿Eliminar calles y lugares?", isPresented: $confirmPlacesRemoval) {
                Button("Eliminar", role: .destructive) { link.removeLocalAtlas(.places) }
                Button("Cancelar", role: .cancel) {}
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
        .confirmationDialog("Capas", isPresented: $layerOpen, titleVisibility: .visible) {
            ForEach(AtlasLayer.available) { item in
                Button(item.title + (item == layer ? " ✓" : "")) { layer = item; crownFocused = true }
            }
            if AtlasStore.installed(.places) { Button("Buscar") { searchOpen = true } }
        }
        .sheet(isPresented: $searchOpen, onDismiss: { crownFocused = true }) {
            AtlasSearchView(near: location ?? center) { place in
                selected = place; center = place.point; follow = false; zoom = place.kind == 1 ? 14 : 16; searchOpen = false
            }
        }
        .onAppear { if let location { center = location } }
        .onChange(of: location) { _, value in if follow, let value { center = value } }
        .onChange(of: gps.position?.timestamp) { _, _ in updateRoute() }
        .onChange(of: gps.goodSignal) { _, good in if !good { routeMatch = nil; offSamples = 0 } }
        .onChange(of: link.guide?.id) { _, _ in guiding = false; routeMatch = nil; offSamples = 0; alerted = false; notifiedTurns.removeAll() }
        .onChange(of: layer) { _, _ in raster = AtlasRasterResult(); features = [] }
        .task(id: requestKey) {
            guard AtlasStore.installed else { roads = []; labels = []; features = []; loading = false; return }
            if !AtlasLayer.available.contains(layer) { layer = .streets; return }
            loading = true
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            guard !Task.isCancelled else { return }
            let c = center, r = radius * 2, z = zoom, k = layer.maxRoadKind(at: zoom)
            let showLabels = layer.showLabels && AtlasStore.installed(.places)
            let package = layer.raster, showRoads = layer.showRoads
            let work = Task.detached(priority: .utility) {
                let roads = showRoads ? try AtlasStore.roads(center: c, radius: r, kind: k) : []
                let places = showLabels ? ((try? AtlasPlaces.labels(center: c, radius: r, zoom: z)) ?? []) : []
                let imagery = try package.map { try AtlasRaster.read($0, center: c, radius: r, zoom: z) } ?? AtlasRasterResult()
                let land = showRoads && package == nil ? try AtlasFeatures.read(center:c,radius:r,zoom:z,limit:700) : []
                return (roads, places, imagery, land)
            }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
                guard !Task.isCancelled else { return }
                roads = result.0; labels = result.1; raster = result.2; features = result.3
                message = package != nil && result.2.tiles.isEmpty ? "Sin imágenes en esta zona" : !showRoads ? "Mapa offline" : result.0.isEmpty ? "Sin vías en esta zona" : result.0.count >= 9001 ? "Acerca para ver más vías" : "Mapa offline"
            } catch {
                guard !Task.isCancelled else { return }
                roads = []; labels = []; features = []; raster = AtlasRasterResult(); message = "Error de lectura"
            }
            loading = false
        }
    }

    private var routeStatus: String {
        guard let routeMatch else { return "Ruta · buscando GPS" }
        if offSamples >= 3 { return "Fuera de ruta · " + metric(routeMatch.deviation) + " m" }
        if routeMatch.deviation<35, let next=nextManeuver(routeMatch.along) {
            return next.1.direction + " · " + metric(max(0,next.1.distance-routeMatch.along)) + " m"
        }
        return "Ruta · " + metric(routeMatch.remaining/1000, decimals: 1) + " km"
    }
    private func nextManeuver(_ along:Double)->(Int,AtlasGuide.Maneuver)? {
        guard let turns=link.guide?.maneuvers else{return nil}
        return turns.enumerated().first { $0.element.distance>=along }
            .map { ($0.offset,$0.element) }
    }
    private func updateRoute() {
        guard guiding, let guide=link.guide, let fix=gps.position, gps.goodSignal,
              fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= 35 else { routeMatch=nil; offSamples=0; return }
        routeMatch=AtlasGuideMath.match(guide.points,latitude:fix.coordinate.latitude,longitude:fix.coordinate.longitude)
        guard let routeMatch else { return }
        if routeMatch.deviation > max(50,fix.horizontalAccuracy*2) {
            offSamples=min(3,offSamples+1)
            if offSamples >= 3 && !alerted { alerted=true; WKInterfaceDevice.current().play(.notification) }
        } else {
            offSamples=0; alerted=false
            if fix.horizontalAccuracy<=20,routeMatch.deviation<25,let next=nextManeuver(routeMatch.along),
               (20...100).contains(next.1.distance-routeMatch.along),notifiedTurns.insert(next.0).inserted {
                WKInterfaceDevice.current().play(.notification)
            }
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




