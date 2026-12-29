import SwiftUI

struct AtlasPhoneMap: View {
    @ObservedObject var link: PhoneLink
    let accent: Color
    @AppStorage("orvex.phone.theme") private var theme = "pulse"
    @AppStorage("atlas.layer.phone") private var layer: AtlasLayer = .streets
    @State private var center = AtlasPoint(latitude: 2.44, longitude: -76.61)
    @State private var zoom = 14.0
    @State private var roads = [AtlasRoad]()
    @State private var labels = [AtlasPlace]()
    @State private var raster = AtlasRasterResult()
    @State private var features = [AtlasFeature]()
    @State private var selected: AtlasPlace?
    @State private var dragOrigin: AtlasPoint?
    @State private var search = false
    @State private var legend = false
    @State private var loading = false
    @State private var failed = false
    @State private var planning = false
    @State private var origin: AtlasRouter.Coordinate?
    @State private var destination: AtlasRouter.Coordinate?
    @State private var destinationName = "Destino"
    @State private var preference = RoutePreference.balanced
    @AppStorage("atlas.favorites.v1") private var favoriteData = Data()
    private struct Favorite: Codable,Identifiable {
        var id=UUID()
        let name:String
        let coordinate:AtlasRouter.Coordinate
    }
    private var favorites:[Favorite] { (try? JSONDecoder().decode([Favorite].self,from:favoriteData)) ?? [] }
    private func saveFavorite() {
        let current=Favorite(name:selected?.name ?? "Punto " + String(favorites.count+1),coordinate:AtlasRouter.Coordinate(center))
        guard favorites.count<100 else{return}
        favoriteData=(try? JSONEncoder().encode(favorites+[current])) ?? favoriteData
    }
    private func deleteFavorite(_ id:UUID) {
        favoriteData=(try? JSONEncoder().encode(favorites.filter{$0.id != id})) ?? favoriteData
    }
    private var radius: Double { AtlasPoint.world / pow(2,zoom) * 0.65 }
    private var requestKey: String {
        let step = radius/4
        return "\(Int(center.x/step)):\(Int(center.y/step)):\(zoom):\(layer.rawValue):\(link.atlasRevision)"
    }
    var body: some View {
        VStack(alignment: .leading,spacing: 10) {
            Picker("Capas",selection: $layer) {
                ForEach(AtlasLayer.available) { item in Text(item.title).tag(item) }
            }.pickerStyle(.menu)
            GeometryReader { geo in
                Canvas { context,size in
                    let factor = Double(min(size.width,size.height))/(2*radius)
                    func point(_ p: AtlasPoint) -> CGPoint {
                        CGPoint(x:Double(size.width)/2+(p.x-center.x)*factor,
                                y:Double(size.height)/2+(p.y-center.y)*factor)
                    }
                    AtlasRaster.paint(raster.tiles, in: context, point: point, factor: factor)
                    let night = theme == "night" || layer == .night
                    if layer.raster == nil { AtlasCartography.features(features, in: context, point: point, night: night) }
                    AtlasCartography.roads(roads, in: context, point: point, night: night, driving: layer == .driving)
                    AtlasLabelPainter.draw(labels,in:context,size:size,ink:.white,point:point,fontSize:11)
                    AtlasGuidePainter.draw(link.guide, in: context, point: point, color: .cyan)
                    if planning {
                        let cross=CGPoint(x:size.width/2,y:size.height/2)
                        var cursor=Path();cursor.move(to:CGPoint(x:cross.x-9,y:cross.y));cursor.addLine(to:CGPoint(x:cross.x+9,y:cross.y))
                        cursor.move(to:CGPoint(x:cross.x,y:cross.y-9));cursor.addLine(to:CGPoint(x:cross.x,y:cross.y+9))
                        context.stroke(cursor,with:.color(.white),lineWidth:1.5)
                        if let origin {
                            let p=point(origin.point)
                            context.fill(Path(ellipseIn:CGRect(x:p.x-6,y:p.y-6,width:12,height:12)),with:.color(.green))
                        }
                        if let destination {
                            let p=point(destination.point)
                            context.fill(Path(ellipseIn:CGRect(x:p.x-6,y:p.y-6,width:12,height:12)),with:.color(.orange))
                        }
                    }
                    if let selected {
                        let p=point(selected.point)
                        context.fill(Path(ellipseIn:CGRect(x:p.x-5,y:p.y-5,width:10,height:10)),with:.color(.orange))
                        context.stroke(Path(ellipseIn:CGRect(x:p.x-9,y:p.y-9,width:18,height:18)),with:.color(.orange),lineWidth:2)
                    }
                }
                .background(AtlasCartography.background(night: theme == "night" || layer == .night))
                .clipShape(RoundedRectangle(cornerRadius:16))
                .gesture(DragGesture(minimumDistance:3).onChanged { v in
                    if dragOrigin == nil { dragOrigin = center; selected=nil }
                    guard let origin=dragOrigin else { return }
                    let units=2*radius/Double(max(1,min(geo.size.width,geo.size.height)))
                    center=AtlasPoint(x:min(AtlasPoint.world,max(0,origin.x-Double(v.translation.width)*units)),
                                      y:min(AtlasPoint.world,max(0,origin.y-Double(v.translation.height)*units)))
                }.onEnded { _ in dragOrigin=nil })
                .overlay(alignment:.topTrailing) {
                    VStack(spacing:8) {
                        button("plus","Acercar") { zoom=min(18,zoom+1) }.disabled(zoom>=18)
                        button("minus","Alejar") { zoom=max(8,zoom-1) }.disabled(zoom<=8)
                        button("magnifyingglass","Buscar lugar") { search=true }.disabled(!AtlasStore.installed(.places))
                    }.padding(8)
                }
                .overlay(alignment:.bottomLeading) {
                    Text("© OpenStreetMap contributors").font(.caption2).padding(5)
                        .background(.black.opacity(0.8),in:Capsule()).padding(8)
                }
                .overlay(alignment:.topLeading) {
                    if loading || failed || (layer.raster != nil && raster.tiles.isEmpty) || (layer.showRoads && roads.isEmpty) {
                        Text(loading ? "Cargando…" : failed ? "Error de lectura" : layer.raster != nil && raster.tiles.isEmpty ? "Sin imágenes" : "Sin vías")
                            .font(.caption2.bold()).padding(6).background(.black.opacity(0.8),in:Capsule()).padding(8)
                    }
                }
            }.frame(height:320)
            if AtlasStore.installed(.routing) {
                Button(planning ? "Cerrar planificador" : "Planificar ruta offline",systemImage:"point.topleft.down.to.point.bottomright.curvepath") { planning.toggle() }
                    .buttonStyle(.borderedProminent)
                if planning {
                    HStack {
                        Button(origin == nil ? "Fijar origen" : "Cambiar origen") { origin=AtlasRouter.Coordinate(center) }.buttonStyle(.bordered)
                        Button(destination == nil ? "Fijar destino" : "Cambiar destino") {
                            destination=AtlasRouter.Coordinate(center);destinationName=selected?.name ?? "Destino"
                        }.buttonStyle(.bordered)
                    }
                    Text("Desplaza el mapa o busca un lugar y fija cada punto en la cruz central.").font(.caption2).foregroundStyle(.secondary)
                    Picker("Preferencia",selection:$preference) { ForEach(RoutePreference.allCases) { p in Text(p.title).tag(p) } }.pickerStyle(.segmented)
                    Button("Calcular ruta") {
                        if let origin,let destination { link.planGuide(from:origin,to:destination,preference:preference,name:destinationName) }
                    }.buttonStyle(.borderedProminent).disabled(origin == nil || destination == nil || link.guideBusy || link.atlasBusy)
                    if link.guideBusy { ProgressView(); Button("Cancelar") { link.cancelRouteCalculation() } }
                    if !link.guideStatus.isEmpty { Text(link.guideStatus).font(.caption).foregroundStyle(.secondary) }
                }
            } else { Text("Importa Colombia.routing para calcular rutas.").font(.caption2).foregroundStyle(.secondary) }
            DisclosureGroup("Favoritos") {
                Button("Guardar centro del mapa",systemImage:"star") { saveFavorite() }
                ForEach(favorites) { favorite in
                    HStack {
                        Button(favorite.name) { center=favorite.coordinate.point;zoom=16;selected=nil }
                        Spacer()
                        Button(role:.destructive){deleteFavorite(favorite.id)} label:{Image(systemName:"trash")}
                    }
                }
            }
            DisclosureGroup("Leyenda", isExpanded: $legend) { AtlasMapLegend() }
            if let guide=link.guide, let first=guide.points.first {
                Button("Ver ruta · " + guide.name) { center=AtlasPoint(latitude:first.latitude,longitude:first.longitude); zoom=14 }
                    .font(.caption)
            }
            if !raster.attribution.isEmpty { Text(raster.attribution).font(.caption2).foregroundStyle(.secondary) }
            if let selected { Label(selected.name,systemImage:"mappin.circle").font(.subheadline) }
            if !AtlasStore.installed(.places) {
                Text("Importa Colombia.places para buscar y ver nombres.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented:$search) {
            NavigationStack {
                AtlasSearchView(near:center) { place in
                    selected=place; center=place.point; zoom=place.kind == 1 ? 14 : 16; search=false
                }.padding().navigationTitle("Buscar offline")
                    .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cerrar") { search=false } } }
            }
        }
        .onChange(of: layer) { _, _ in raster = AtlasRasterResult(); features = [] }
        .task(id:requestKey) {
            if !AtlasLayer.available.contains(layer) { layer = .streets; return }
            loading=true; failed=false
            do { try await Task.sleep(for:.milliseconds(180)) } catch { return }
            let c=center,r=radius*2,z=zoom,k=layer.maxRoadKind(at:zoom)
            let showLabels = layer.showLabels && AtlasStore.installed(.places)
            let package = layer.raster, showRoads = layer.showRoads
            let work=Task.detached(priority:.utility) {
                let roads = showRoads ? try AtlasStore.roads(center: c, radius: r, kind: k) : []
                let places=showLabels ? ((try? AtlasPlaces.labels(center:c,radius:r,zoom:z)) ?? []) : []
                let imagery = try package.map { try AtlasRaster.read($0, center: c, radius: r, zoom: z) } ?? AtlasRasterResult()
                let land = showRoads && package == nil ? try AtlasFeatures.read(center:c,radius:r,zoom:z,limit:1200) : []
                return (roads, places, imagery, land)
            }
            do {
                let result=try await withTaskCancellationHandler(operation:{try await work.value},onCancel:{work.cancel()})
                guard !Task.isCancelled else { return }
                roads = result.0; labels = result.1; raster = result.2; features = result.3
            } catch {
                guard !Task.isCancelled else { return }
                roads=[]; labels=[]; features=[]; raster = AtlasRasterResult(); failed=true
            }
            loading=false
        }
    }
    private func button(_ icon:String,_ label:String,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:19,weight:.semibold)).frame(width:44,height:44)
                .background(.black.opacity(0.85),in:Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}



