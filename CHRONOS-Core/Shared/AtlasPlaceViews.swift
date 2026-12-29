import SwiftUI

enum AtlasLabelPainter {
    static func draw(_ labels: [AtlasPlace], in context: GraphicsContext, size: CGSize,
                     ink: Color, point: (AtlasPoint) -> CGPoint, fontSize: CGFloat = 10) {
        var occupied = [CGRect]()
        var names = Set<String>()
        for label in labels {
            let p = point(label.point)
            guard p.x > 8, p.y > 28, p.x < size.width-8, p.y < size.height-36 else { continue }
            let text = context.resolve(Text(label.name).font(.system(size: fontSize, weight: label.kind == 1 ? .bold : .medium)).foregroundColor(ink))
            let measured = text.measure(in: CGSize(width: size.width*0.7, height: 24))
            let rect = CGRect(x:p.x-measured.width/2-3,y:p.y-measured.height/2-2,width:measured.width+6,height:measured.height+4)
            guard rect.minX >= 2, rect.maxX <= size.width-2, !occupied.contains(where:{ $0.intersects(rect) }),
                  names.insert(label.name).inserted else { continue }
            occupied.append(rect)
            context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(.black.opacity(0.72)))
            context.draw(text, at: p)
        }
    }
}

struct AtlasSearchView: View {
    let near: AtlasPoint
    let onSelect: (AtlasPlace) -> Void
    @State private var text = ""
    @State private var results = [AtlasPlace]()
    @State private var searching = false
    @State private var failed = false
    var body: some View {
        VStack(spacing: 6) {
            TextField("Buscar lugar o calle", text: $text)

            if searching { ProgressView().controlSize(.small) }
            if failed { Text("Error de lectura").font(.caption) }
            if !searching && !failed && text.count >= 2 && results.isEmpty {
                Text("Sin resultados").font(.caption).foregroundStyle(.secondary)
            }
            List(results) { result in
                Button { onSelect(result) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.name).lineLimit(2)
                        Text(result.category + " · " + distance(result.point)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }.listStyle(.plain)
        }
        .task(id: text) {
            results = []; failed = false; searching = text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
            guard searching else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            let input = text, origin = near
            let work = Task.detached(priority: .utility) { try AtlasPlaces.search(input, near: origin) }
            do {
                let value = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
                guard !Task.isCancelled else { return }
                results = value
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
            searching = false
        }
    }
    private func distance(_ p: AtlasPoint) -> String {
        let lat = atan(sinh(Double.pi * (1-2*near.y/AtlasPoint.world)))
        let km = hypot(p.x-near.x,p.y-near.y) * 40_075 / AtlasPoint.world * cos(lat)
        return km < 1 ? "\(Int(km*1000)) m" : String(format:"%.1f km",km)
    }
}
