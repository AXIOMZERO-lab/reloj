import SwiftUI

enum AtlasCartography {
    static func background(night:Bool)->Color {
        night ? Color(red:0.035,green:0.045,blue:0.065) : Color(red:0.105,green:0.15,blue:0.17)
    }
    private static func color(_ r:Double,_ g:Double,_ b:Double,night:Bool)->Color {
        let scale=night ? 0.62 : 1.0
        return Color(red:r*scale,green:g*scale,blue:b*scale)
    }
    static func features(_ features:[AtlasFeature],in context:GraphicsContext,point:(AtlasPoint)->CGPoint,night:Bool) {
        for kind in [1,4,2,3,5,6] {
            let tone:Color
            switch kind {
            case 1: tone=color(0.13,0.33,0.23,night:night)
            case 2: tone=color(0.18,0.43,0.27,night:night)
            case 3: tone=color(0.12,0.41,0.65,night:night)
            case 4: tone=color(0.25,0.28,0.31,night:night)
            case 5: tone=color(0.24,0.61,0.89,night:night)
            default: tone=color(0.41,0.44,0.46,night:night)
            }
            for feature in features where feature.kind==kind {
                var path=Path()
                for part in feature.parts {
                    guard let first=part.first else { continue }
                    path.move(to:point(first))
                    for p in part.dropFirst() { path.addLine(to:point(p)) }
                    if kind != 5 { path.closeSubpath() }
                }
                if kind==5 { context.stroke(path,with:.color(tone),style:StrokeStyle(lineWidth:1.4,lineCap:.round,lineJoin:.round)) }
                else { context.fill(path,with:.color(tone),style:FillStyle(eoFill:true)) }
            }
        }
    }
    static func roadStyle(kind:Int,surface:Int,night:Bool,driving:Bool)->(Color,StrokeStyle) {
        let width:CGFloat = kind==1 ? 3.4 : kind==2 ? 2.7 : kind==3 ? 1.9 : kind==4 ? 1.35 : 1.1
        let tone:Color
        let dash:[CGFloat]
        if surface==3 { tone=color(0.39,0.83,0.48,night:night); dash=[2,3] }
        else if surface==2 { tone=color(0.91,0.62,0.34,night:night); dash=[5,3] }
        else if surface==4 || (kind==5 && surface==0) { tone=color(0.74,0.70,0.55,night:night); dash=[3,3] }
        else {
            dash=[]
            switch kind {
            case 1: tone=color(1,0.55,0.21,night:night)
            case 2: tone=color(1,0.86,0.38,night:night)
            case 3: tone=color(0.87,0.84,0.71,night:night)
            case 4: tone=color(0.91,0.94,0.97,night:night)
            default: tone=color(0.70,0.75,0.77,night:night)
            }
        }
        return (tone,StrokeStyle(lineWidth:width*(driving ? 1.18 : 1),lineCap:.round,lineJoin:.round,dash:dash))
    }
    static func roads(_ roads:[AtlasRoad],in context:GraphicsContext,point:(AtlasPoint)->CGPoint,night:Bool,driving:Bool) {
        for kind in (1...5).reversed() { for surface in 0...4 {
            var path=Path()
            for road in roads where road.kind==kind && road.surface==surface {
                path.move(to:point(road.a)); path.addLine(to:point(road.b))
            }
            let (color,style)=roadStyle(kind:kind,surface:surface,night:night,driving:driving)
            if kind<=3 && surface<2 {
                context.stroke(path,with:.color(.black.opacity(0.75)),style:StrokeStyle(lineWidth:style.lineWidth+1.2,lineCap:.round,lineJoin:.round))
            }
            context.stroke(path,with:.color(color),style:style)
        }}
    }
}

struct AtlasMapLegend: View {
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            line("Carretera principal",kind:1,surface:1)
            line("Carretera secundaria",kind:2,surface:1)
            line("Calle",kind:4,surface:1)
            line("Destapada registrada",kind:3,surface:2)
            line("Sendero",kind:5,surface:3)
            line("Camino, superficie desconocida",kind:5,surface:4)
            HStack { RoundedRectangle(cornerRadius:2).fill(Color(red:0.12,green:0.41,blue:0.65)).frame(width:23,height:8); Text("Agua") }
            HStack { RoundedRectangle(cornerRadius:2).fill(Color(red:0.18,green:0.43,blue:0.27)).frame(width:23,height:8); Text("Vegetación") }
        }.font(.caption2)
    }
    private func line(_ title:String,kind:Int,surface:Int)->some View {
        let (color,style)=AtlasCartography.roadStyle(kind:kind,surface:surface,night:false,driving:false)
        return HStack {
            Path { p in p.move(to:CGPoint(x:0,y:5)); p.addLine(to:CGPoint(x:24,y:5)) }
                .stroke(color,style:style).frame(width:24,height:10)
            Text(title)
        }
    }
}
