import SwiftUI
import UniformTypeIdentifiers
private struct GPXDocument: FileDocument {
    static var readableContentTypes: [UTType] { [UTType(filenameExtension:"gpx") ?? .xml] }
    var data: Data
    init(data:Data) { self.data=data }
    init(configuration:ReadConfiguration) throws { data=configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}

struct RouteReport: View {
    let trip: TripSummary
    @ObservedObject var link: PhoneLink
    let accent: Color
    @Environment(\.dismiss) private var dismiss
    @State private var samples: [RouteSample] = []
    @State private var roads: [AtlasRoad] = []
    @State private var export = false
    @State private var document: GPXDocument?
    @State private var exportError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(trip.date.formatted(date: .long, time: .shortened)).foregroundStyle(.secondary)
                Text(metric(trip.distance / 1000, decimals: 2) + " km").font(.system(size: 44, weight: .heavy, design: .rounded)).foregroundStyle(accent)
                if !samples.isEmpty {
                    Button("Exportar GPX", systemImage: "square.and.arrow.up") {
                        document=GPXDocument(data:AtlasGuide.gpx(samples)); export=true
                    }.buttonStyle(.bordered)
                    if let exportError { Text(exportError).font(.caption) }
                    routeCanvas.frame(height: 270).clipShape(RoundedRectangle(cornerRadius: 16))
                    Text(roads.isEmpty ? "Trazado GPS · sin cartografía local" : "© OpenStreetMap contributors").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text((trip.routeCount ?? 0) > 0 ? "Ruta pendiente de sincronización" : "Sin trazado GPS").font(.caption).foregroundStyle(.secondary)
                }
                HStack { value("Duración", clockDuration(trip.wallDuration ?? trip.duration)); value("Máxima", metric(trip.maxSpeed) + " km/h") }
                HStack { value("Media GPS", metric(trip.averageSpeed, decimals: 1) + " km/h"); value("Ascenso", metric(trip.ascent) + " m") }
                HStack { value("Incl. media est.", metric(trip.averageLean, decimals: 1) + "°"); value("Incl. máx. est.", metric(trip.maxLean, decimals: 1) + "°") }
                if let coverage = trip.speedCoverage { value("Cobertura de velocidad", metric(100 * coverage) + "%") }
                if let coverage = trip.leanCoverage { value("Cobertura de inclinación estimada", metric(100 * coverage) + "%") }
                if let moving = trip.movingSeconds, let stopped = trip.stationarySeconds {
                    HStack { value("En movimiento", clockDuration(moving)); value("Detenido", clockDuration(stopped)) }
                }
            }.padding()
        }.navigationTitle("Recorrido")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } } }
        .fileExporter(isPresented:$export, document:document, contentType:GPXDocument.readableContentTypes[0],
                      defaultFilename:"AXIORVAN-" + String(trip.id.uuidString.prefix(8))) { result in
            if case .failure(let error)=result { exportError=error.localizedDescription }
        }
        .task(id: link.routeRevision) {
            let id = trip.id
            let result = await Task.detached(priority: .utility) { RouteArchive.read(id) }.value
            guard !Task.isCancelled else { return }
            samples = result
            roads = []
            if let bounds, AtlasStore.installed {
                let c = bounds.center, r = bounds.radius
                let result = await Task.detached(priority: .utility) { (try? AtlasStore.roads(center: c, radius: r * 2, kind: r > 12000 ? 2 : 5)) ?? [] }.value
                if !Task.isCancelled { roads = result }
            }
        }
    }
    private var bounds: (center: AtlasPoint, radius: Double)? {
        let points = samples.map { AtlasPoint(latitude: $0.latitude, longitude: $0.longitude) }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return nil }
        return (AtlasPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2), max(30, max(maxX - minX, maxY - minY) * 0.62))
    }
    private var routeCanvas: some View {
        Canvas { ctx, size in
            guard let bounds else { return }
            let f = Double(min(size.width, size.height)) / (2 * bounds.radius)
            func point(_ p: AtlasPoint) -> CGPoint {
                CGPoint(x: Double(size.width) / 2 + (p.x - bounds.center.x) * f,
                        y: Double(size.height) / 2 + (p.y - bounds.center.y) * f)
            }
            for kind in (1...5).reversed() {
                var path = Path()
                for road in roads where road.kind == kind {
                    path.move(to: point(road.a)); path.addLine(to: point(road.b))
                }
                ctx.stroke(path, with: .color(.gray.opacity(kind < 3 ? 0.55 : 0.27)), lineWidth: kind < 3 ? 1.5 : 0.6)
            }
            var route = Path()
            var last: CGPoint?
            for sample in samples {
                let p = point(AtlasPoint(latitude: sample.latitude, longitude: sample.longitude))
                if last == nil || sample.segment { route.move(to: p) } else { route.addLine(to: p) }
                last = p
            }
            ctx.stroke(route, with: .color(accent), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            if let first = samples.first {
                let p = point(AtlasPoint(latitude: first.latitude, longitude: first.longitude))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x-4, y:p.y-4,width:8,height:8)), with: .color(.green))
            }
            if let last { ctx.fill(Path(ellipseIn: CGRect(x:last.x-4,y:last.y-4,width:8,height:8)), with: .color(.orange)) }
        }.background(Color(red: 0.06, green: 0.09, blue: 0.13))
            .accessibilityLabel("Trazado GPS del viaje")
    }
    private func value(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(text).font(.title3.bold()).monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
        }.orvCard()
    }
}

