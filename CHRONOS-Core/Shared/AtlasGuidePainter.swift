import SwiftUI
enum AtlasGuidePainter {
    static func draw(_ guide: AtlasGuide?, in context: GraphicsContext, point:(AtlasPoint)->CGPoint, color:Color) {
        guard let guide else { return }
        var path=Path()
        for (i,p) in guide.points.enumerated() {
            let pt=point(AtlasPoint(latitude:p.latitude,longitude:p.longitude))
            if i == 0 || p.segment { path.move(to:pt) } else { path.addLine(to:pt) }
        }
        context.stroke(path,with:.color(.black.opacity(0.8)),style:StrokeStyle(lineWidth:5,lineCap:.round,lineJoin:.round))
        context.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
    }
}
