import SwiftUI

struct AtlasPhoneMap: View {
    @ObservedObject var link: PhoneLink
    let accent: Color
    @AppStorage("atlas.layer.phone") private var layer: AtlasLayer = .streets
    @State private var center = AtlasPoint(latitude: 2.44, longitude: -76.61)
    @State private var zoom = 14.0
    @State private var roads = [AtlasRoad]()
    @State private var labels = [AtlasPlace]()
    @State private var selected: AtlasPlace?
    @State private var dragOrigin: AtlasPoint?
    @State private var search = false
    @State private var loading = false
    @State private var failed = false
    private var radius: Double { AtlasPoint.world / pow(2,zoom) * 0.65 }
    private var requestKey: String {
        let step = radius/4
        return "\(Int(center.x/step)):\(Int(center.y/step)):\(zoom):\(layer.rawValue):\(link.atlasRevision)"
    }
    var body: some View {
        VStack(alignment: .leading,spacing: 10) {
            Picker("Capas",selection: $layer) {
                ForEach(AtlasLayer.allCases) { item in Text(item.title).tag(item) }
            }.pickerStyle(.segmented)
            GeometryReader { geo in
                Canvas { context,size in
                    let factor = Double(min(size.width,size.height))/(2*radius)
                    func point(_ p: AtlasPoint) -> CGPoint {
                        CGPoint(x:Double(size.width)/2+(p.x-center.x)*factor,
                                y:Double(size.height)/2+(p.y-center.y)*factor)
                    }
                    for kind in (1...5).reversed() {
                        var path = Path()
                        for road in roads where road.kind == kind {
                            path.move(to:point(road.a)); path.addLine(to:point(road.b))
                        }
                        let colors: [Color] = [accent,.cyan,Color(white:0.70),Color(white:0.47),Color(white:0.32)]
                        context.stroke(path,with:.color(colors[kind-1]),style:StrokeStyle(lineWidth:kind <= 2 ? (layer == .driving ? 3 : 2) : 1,lineCap:.round))
                    }
                    AtlasLabelPainter.draw(labels,in:context,size:size,ink:.white,point:point,fontSize:11)
                    if let selected {
                        let p=point(selected.point)
                        context.fill(Path(ellipseIn:CGRect(x:p.x-5,y:p.y-5,width:10,height:10)),with:.color(.orange))
                        context.stroke(Path(ellipseIn:CGRect(x:p.x-9,y:p.y-9,width:18,height:18)),with:.color(.orange),lineWidth:2)
                    }
                }
                .background(Color(red:0.035,green:0.055,blue:0.075))
                .clipShape(RoundedRectangle(cornerRadius:16))
                .gesture(DragGesture(minimumDistance:3).onChanged { v in
                    if dragOrigin == nil { dragOrigin = center }
                    guard let origin=dragOrigin else { return }
                    let units=2*radius/Double(max(1,min(geo.size.width,geo.size.height)))
                    center=AtlasPoint(x:min(AtlasPoint.world,max(0,origin.x-Double(v.translation.width)*units)),
                                      y:min(AtlasPoint.world,max(0,origin.y-Double(v.translation.height)*units)))
                }.onEnded { _ in dragOrigin=nil })
                .overlay(alignment:.topTrailing) {
                    VStack(spacing:8) {
                        button("plus","Acercar") { zoom=min(17,zoom+1) }.disabled(zoom>=17)
                        button("minus","Alejar") { zoom=max(11,zoom-1) }.disabled(zoom<=11)
                        button("magnifyingglass","Buscar lugar") { search=true }.disabled(!AtlasStore.installed(.places))
                    }.padding(8)
                }
                .overlay(alignment:.bottomLeading) {
                    Text("© OpenStreetMap contributors").font(.caption2).padding(5)
                        .background(.black.opacity(0.8),in:Capsule()).padding(8)
                }
                .overlay(alignment:.topLeading) {
                    Text(loading ? "Cargando…" : failed ? "Error de lectura" : roads.isEmpty ? "Sin vías" : "OFFLINE")
                        .font(.caption2.bold()).padding(6).background(.black.opacity(0.8),in:Capsule()).padding(8)
                }
            }.frame(height:320)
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
        .task(id:requestKey) {
            loading=true; failed=false
            do { try await Task.sleep(for:.milliseconds(180)) } catch { return }
            let c=center,r=radius*2,z=zoom,k=layer.maxRoadKind(at:zoom)
            let showLabels=layer == .streets && AtlasStore.installed(.places)
            let work=Task.detached(priority:.utility) {
                let roads=try AtlasStore.roads(center:c,radius:r,kind:k)
                let places=showLabels ? ((try? AtlasPlaces.labels(center:c,radius:r,zoom:z)) ?? []) : []
                return (roads,places)
            }
            do {
                let result=try await withTaskCancellationHandler(operation:{try await work.value},onCancel:{work.cancel()})
                guard !Task.isCancelled else { return }
                roads=result.0; labels=result.1
            } catch {
                guard !Task.isCancelled else { return }
                roads=[]; labels=[]; failed=true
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
