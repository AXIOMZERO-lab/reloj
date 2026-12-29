import Foundation
import SQLite3

enum RoutePreference: String, CaseIterable, Identifiable, Sendable {
    case balanced, paved, rural
    var id:String { rawValue }
    var title:String { self == .balanced ? "Equilibrada" : self == .paved ? "Pavimentada" : "Rural" }
    func cost(_ surface:Int,_ kind:Int)->Double {
        switch self {
        case .balanced: return surface==2 || surface==3 ? 1.7 : kind>=4 ? 1.18 : 1
        case .paved: return surface==2 || surface==3 ? 5 : surface==0 ? 1.5 : 1
        case .rural: return kind>=3 ? 1 : 1.65
        }
    }
}
enum AtlasRouter {
    enum Failure:LocalizedError {
        case missing, noRoad, noRoute, limit, corrupt
        var errorDescription:String? {
            switch self {
            case .missing:return "Importa Colombia.routing."
            case .noRoad:return "No hay un punto vial cercano. Ajusta el origen o destino."
            case .noRoute:return "No se encontró una ruta compatible con las restricciones conocidas."
            case .limit:return "Ruta demasiado extensa para el cálculo local. Divide el viaje en etapas."
            case .corrupt:return "Error al leer el grafo vial."
            }
        }
    }
    struct Coordinate:Codable,Equatable,Sendable {
        let lat:Double
        let lon:Double
        init(lat:Double,lon:Double){self.lat=lat;self.lon=lon}
        init(_ p:AtlasPoint) {
            lat=atan(sinh(.pi*(1-2*p.y/AtlasPoint.world)))*180 / .pi
            lon=p.x/AtlasPoint.world*360-180
        }
        var point:AtlasPoint { AtlasPoint(latitude:lat,longitude:lon) }
        func distance(_ p:Self)->Double {
            let dy=(p.lat-lat)*Double.pi/180,dx=(p.lon-lon)*Double.pi/180
            let a=pow(sin(dy/2),2)+cos(lat * .pi/180)*cos(p.lat * .pi/180)*pow(sin(dx/2),2)
            return 12_742_000*asin(min(1,sqrt(max(0,a))))
        }
    }
    private struct Node:Sendable { let id:Int64; let coord:Coordinate }
    private struct Edge { let node:Node; let way:Int64; let meters:Double; let surface:Int; let kind:Int }
    private struct Key:Hashable { let id:Int64; let way:Int64; let previous:Int64 }
    private struct Record { let parent:Key?; let coord:Coordinate; let cost:Double; let length:Double }
    private struct QueueItem { let key:Key; let priority:Double; let cost:Double }
    private struct Heap {
        var a=[QueueItem]()
        mutating func push(_ item:QueueItem) {
            a.append(item); var i=a.count-1
            while i>0 { let p=(i-1)/2; if a[p].priority<=a[i].priority {break};a.swapAt(p,i);i=p }
        }
        mutating func pop()->QueueItem? {
            guard !a.isEmpty else{return nil}
            if a.count==1{return a.removeLast()}
            let out=a[0];let last=a.removeLast();a[0]=last;var i=0
            while true { let l=i*2+1,r=l+1;guard l<a.count else{break};let c=r<a.count && a[r].priority<a[l].priority ? r:l
                if a[i].priority<=a[c].priority{break};a.swapAt(i,c);i=c }
            return out
        }
    }
    private final class Graph {
        let db:OpaquePointer
        var snap:OpaquePointer?,edges:OpaquePointer?,turns:OpaquePointer?,names:OpaquePointer?
        init(_ url:URL)throws {
            db=try AtlasStore.open(url)
            let statements=[
                "SELECT n.id,n.lat,n.lon FROM node_bounds b JOIN nodes n ON n.id=b.id WHERE b.minlat>=? AND b.maxlat<=? AND b.minlon>=? AND b.maxlon<=? ORDER BY (n.lat-?)*(n.lat-?)+(n.lon-?)*(n.lon-?) LIMIT 1",
                "SELECT dst,way,meters,surface,kind,lat,lon FROM edges WHERE src=?",
                "SELECT to_way,mode FROM turns WHERE via=? AND from_way=?",
                "SELECT name FROM names WHERE way=?"
            ]
            var prepared=[OpaquePointer?]()
            for sql in statements {
                var stmt:OpaquePointer?
                if sqlite3_prepare_v2(db,sql,-1,&stmt,nil) != SQLITE_OK {
                    prepared.forEach { sqlite3_finalize($0) }; sqlite3_finalize(stmt);sqlite3_close(db);throw Failure.corrupt
                }
                prepared.append(stmt)
            }
            snap=prepared[0];edges=prepared[1];turns=prepared[2];names=prepared[3]
            sqlite3_progress_handler(db,1000,{_ in Task.isCancelled ? 1 : 0},nil)
        }
        deinit { for s in [snap,edges,turns,names]{sqlite3_finalize(s)};sqlite3_close(db) }
        func nearest(_ p:Coordinate)throws->Node {
            guard p.lat.isFinite,p.lon.isFinite,(-85...85).contains(p.lat),(-180...180).contains(p.lon) else{throw Failure.noRoad}
            let y=p.lat*1e6,x=p.lon*1e6,delta=6000.0
            sqlite3_reset(snap)
            for (i,v) in [y-delta,y+delta,x-delta,x+delta,y,y,x,x].enumerated(){sqlite3_bind_double(snap,Int32(i+1),v)}
            guard sqlite3_step(snap)==SQLITE_ROW else{throw Failure.noRoad}
            let node=Node(id:sqlite3_column_int64(snap,0),coord:Coordinate(lat:sqlite3_column_double(snap,1)/1e6,lon:sqlite3_column_double(snap,2)/1e6))
            guard p.distance(node.coord)<=500 else{throw Failure.noRoad}
            return node
        }
        func outgoing(_ id:Int64)throws->[Edge] {
            sqlite3_reset(edges);sqlite3_bind_int64(edges,1,id);var out=[Edge]()
            while true {
                let code=sqlite3_step(edges)
                if code==SQLITE_DONE{return out}
                if code==SQLITE_INTERRUPT{throw CancellationError()}
                guard code==SQLITE_ROW else{throw Failure.corrupt}
                let meters=sqlite3_column_double(edges,2)
                guard meters.isFinite,meters>0 else{continue}
                let n=Node(id:sqlite3_column_int64(edges,0),coord:Coordinate(lat:sqlite3_column_double(edges,5)/1e6,lon:sqlite3_column_double(edges,6)/1e6))
                out.append(Edge(node:n,way:sqlite3_column_int64(edges,1),meters:meters,surface:Int(sqlite3_column_int(edges,3)),kind:Int(sqlite3_column_int(edges,4))))
            }
        }
        func rules(_ key:Key)throws->[(Int64,Int)] {
            guard key.way != 0 else{return []}
            sqlite3_reset(turns);sqlite3_bind_int64(turns,1,key.id);sqlite3_bind_int64(turns,2,key.way)
            var out=[(Int64,Int)]()
            while true {
                let code=sqlite3_step(turns);if code==SQLITE_DONE{return out};guard code==SQLITE_ROW else{throw Failure.corrupt}
                out.append((sqlite3_column_int64(turns,0),Int(sqlite3_column_int(turns,1))))
            }
        }
        func name(_ way:Int64)->String? {
            sqlite3_reset(names);sqlite3_bind_int64(names,1,way)
            guard sqlite3_step(names)==SQLITE_ROW,let s=sqlite3_column_text(names,0) else{return nil}
            return String(cString:s)
        }
    }
    private static func permitted(_ rules:[(Int64,Int)],_ edge:Edge,_ key:Key)->Bool {
        let sameBack=edge.node.id==key.previous
        let only=rules.filter{$0.1==1 || $0.1==3 || $0.1==4}
        if !only.isEmpty && !only.contains(where:{$0.0==edge.way && ($0.1==1 || ($0.1==3 && !sameBack) || ($0.1==4 && sameBack))}){return false}
        return !rules.contains(where:{$0.0==edge.way && ($0.1==0 || ($0.1==2 && sameBack))})
    }
    static func calculate(from:Coordinate,to:Coordinate,preference:RoutePreference,name:String,file:URL=AtlasStore.url(.routing))throws->AtlasGuide {
        guard FileManager.default.fileExists(atPath:file.path) else{throw Failure.missing}
        let graph=try Graph(file),start=try graph.nearest(from),end=try graph.nearest(to)
        guard start.id != end.id else{throw Failure.noRoute}
        let first=Key(id:start.id,way:0,previous:0)
        var records=[first:Record(parent:nil,coord:start.coord,cost:0,length:0)]
        var heap=Heap();heap.push(QueueItem(key:first,priority:start.coord.distance(end.coord),cost:0))
        var visited=0,goal:Key?
        let startTime=Date()
        while let item=heap.pop() {
            if Task.isCancelled{throw CancellationError()}
            guard let record=records[item.key],record.cost==item.cost else{continue}
            if item.key.id==end.id {goal=item.key;break}
            visited+=1
            if visited>350000 || (visited%1000==0 && Date().timeIntervalSince(startTime)>55){throw Failure.limit}
            let rules=try graph.rules(item.key)
            for edge in try graph.outgoing(item.key.id) where permitted(rules,edge,item.key) {
                let back=edge.node.id==item.key.previous
                let cost=record.cost+edge.meters*preference.cost(edge.surface,edge.kind)+(back ? 35 : 0)
                let next=Key(id:edge.node.id,way:edge.way,previous:item.key.id)
                if records[next].map({$0.cost<=cost})==true{continue}
                records[next]=Record(parent:item.key,coord:edge.node.coord,cost:cost,length:record.length+edge.meters)
                heap.push(QueueItem(key:next,priority:cost+edge.node.coord.distance(end.coord),cost:cost))
            }
        }
        guard let goal else{throw Failure.noRoute}
        var keys=[Key]();var cursor:Key?=goal
        while let k=cursor {keys.append(k);cursor=records[k]?.parent}
        keys.reverse()
        guard keys.count<=30000 else{throw Failure.limit}
        let points=keys.enumerated().compactMap{ i,k->AtlasGuide.Point? in
            guard let c=records[k]?.coord else{return nil}
            return AtlasGuide.Point(latitude:c.lat,longitude:c.lon,segment:i==0)
        }
        var maneuvers=[AtlasGuide.Maneuver]()
        func bearing(_ a:Coordinate,_ b:Coordinate)->Double {
            atan2((b.lon-a.lon)*cos(a.lat * .pi/180),b.lat-a.lat)*180 / .pi
        }
        if keys.count>2 {
            for i in 1..<(keys.count-1) where keys[i].way != keys[i+1].way {
                guard let a=records[keys[i-1]],let b=records[keys[i]],let c=records[keys[i+1]] else{continue}
                let turn=(bearing(b.coord,c.coord)-bearing(a.coord,b.coord)+540).truncatingRemainder(dividingBy:360)-180
                guard abs(turn)>=35 else{continue}
                let dir=abs(turn)>150 ? "Retorno" : turn>0 ? "Derecha" : "Izquierda"
                maneuvers.append(.init(distance:b.length,direction:dir,road:graph.name(keys[i+1].way)))
            }
        }
        let guide=AtlasGuide(id:UUID(),name:String(name.prefix(160)),points:points,maneuvers:maneuvers,routeMeters:records[goal]?.length,originSnap:from.distance(start.coord),destinationSnap:to.distance(end.coord))
        guard guide.valid else{throw Failure.noRoute}
        return guide
    }
}
