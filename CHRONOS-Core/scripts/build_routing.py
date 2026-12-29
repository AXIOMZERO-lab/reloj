#!/usr/bin/env python3
"""Offline motorcycle routing graph derived from OSM. Geometry uses actual OSM nodes."""
import argparse, math, pathlib, sqlite3
from datetime import datetime,timezone
from build_atlas import CLASSES

MOTOR={"motorway","motorway_link","trunk","trunk_link","primary","primary_link","secondary","secondary_link","tertiary","tertiary_link","unclassified","residential","living_street","service","road","track"}
ALLOW={"yes","designated","permissive","official"}
SOFT={"unpaved","gravel","fine_gravel","compacted","ground","dirt","earth","mud","sand","grass","rock","clay","pebblestone"}
HARD={"paved","asphalt","concrete","concrete:plates","concrete:lanes","paving_stones","sett","cobblestone","chipseal"}
ACCESS=("motorcycle","motor_vehicle","vehicle","access")
def allowed(t):
    if any(t.get(k+":conditional") for k in ACCESS) or t.get("oneway:conditional") or t.get("oneway:motorcycle:conditional"): return False
    val=next((t.get(k) for k in ACCESS if t.get(k) is not None),None)
    return val is None or val in ALLOW

def road(t):
    h=t.get("highway")
    if h not in MOTOR or t.get("area")=="yes" or t.get("service") in ("driveway","parking_aisle","emergency_access") or not allowed(t): return None
    one=t.get("oneway:motorcycle") or t.get("oneway")
    if one is None: one="yes" if t.get("junction") in ("roundabout","circular") or h=="motorway" else "no"
    if one not in ("yes","1","true","no","0","false","-1"): return None
    direction=1 if one in ("yes","1","true") else -1 if one=="-1" else 0
    material=t.get("surface")
    surf=2 if material in SOFT else 1 if material in HARD else 0
    if h=="track" and surf==0: surf=3
    return direction,surf,CLASSES[h]

def distance(a,b):
    y1,x1=map(math.radians,a); y2,x2=map(math.radians,b)
    h=math.sin((y2-y1)/2)**2+math.cos(y1)*math.cos(y2)*math.sin((x2-x1)/2)**2
    return 6371000*2*math.asin(min(1,math.sqrt(max(0,h))))

def create(db):
    db.executescript("""
      PRAGMA synchronous=OFF;
      PRAGMA journal_mode=DELETE;
      CREATE TABLE atlas_meta(key TEXT PRIMARY KEY,value TEXT NOT NULL);
      INSERT INTO atlas_meta VALUES('format','chronos-routing-1');
      INSERT INTO atlas_meta VALUES('source','OpenStreetMap contributors; ODbL 1.0');
      CREATE TABLE nodes(id INTEGER PRIMARY KEY,lat INTEGER NOT NULL,lon INTEGER NOT NULL);
      CREATE TABLE edges(src INTEGER NOT NULL,dst INTEGER NOT NULL,way INTEGER NOT NULL,
        meters REAL NOT NULL,surface INTEGER NOT NULL,kind INTEGER NOT NULL,lat INTEGER NOT NULL,lon INTEGER NOT NULL);
      CREATE TABLE turns(via INTEGER NOT NULL,from_way INTEGER NOT NULL,to_way INTEGER NOT NULL,mode INTEGER NOT NULL);
      CREATE TABLE names(way INTEGER PRIMARY KEY,name TEXT NOT NULL);
      CREATE VIRTUAL TABLE node_bounds USING rtree_i32(id,minlat,maxlat,minlon,maxlon);
    """)

def finish(db):
    db.executescript("""
      CREATE INDEX edges_src ON edges(src);
      CREATE INDEX turns_via ON turns(via,from_way);
      INSERT INTO node_bounds SELECT id,lat,lat,lon,lon FROM nodes;
    """)
    n=db.execute("SELECT count(*) FROM nodes").fetchone()[0]
    e=db.execute("SELECT count(*) FROM edges").fetchone()[0]
    if not n or not e or db.execute("PRAGMA quick_check").fetchone()[0]!="ok": raise RuntimeError("Invalid routing graph")
    db.executemany("INSERT INTO atlas_meta VALUES (?,?)",[("nodes",str(n)),("edges",str(e)),("created_utc",datetime.now(timezone.utc).isoformat())])
    db.commit()
    print(f"{n:,} nodes; {e:,} directed edges; {db.execute('SELECT count(*) FROM turns').fetchone()[0]:,} turn rules")

def build(source,out):
    import osmium
    temp=out.with_suffix(".building");temp.unlink(missing_ok=True)
    db=sqlite3.connect(temp)
    try:
        create(db)
        blocked_nodes=set();blocked_ways=set();rules=[]
        class Restrictions(osmium.SimpleHandler):
            def node(self,n):
                t=n.tags
                if not allowed(t) or (t.get("barrier") in ("bollard","block","jersey_barrier","cycle_barrier","stile","kissing_gate","gate","lift_gate","swing_gate","chain") and not any(t.get(k) in ALLOW for k in ACCESS)):
                    blocked_nodes.add(n.id)
            def relation(self,r):
                t=r.tags
                if t.get("type") not in ("restriction","restriction:motorcycle","restriction:motor_vehicle","restriction:vehicle"): return
                exc=set((t.get("except") or "").replace(" ","").split(";"))
                if exc.intersection({"motorcycle","motor_vehicle","vehicle"}): return
                mode=t.get("restriction:motorcycle") or t.get("restriction:motor_vehicle") or t.get("restriction:vehicle") or t.get("restriction")
                if not mode and not any(tag.k in ("restriction:conditional","restriction:motorcycle:conditional","restriction:motor_vehicle:conditional","restriction:vehicle:conditional") for tag in t): return
                frm=[m.ref for m in r.members if m.role=="from" and m.type=="w"]
                to=[m.ref for m in r.members if m.role=="to" and m.type=="w"]
                vias=[m.ref for m in r.members if m.role=="via" and m.type=="n"]
                viaways=[m.ref for m in r.members if m.role=="via" and m.type=="w"]
                if viaways:
                    # Conservative until full via-way automaton is available.
                    blocked_ways.update(viaways);return
                if len(vias)!=1 or not frm or not to or not mode:
                    blocked_ways.update(frm);return
                for f in frm:
                    for end in to:
                        rule=2 if mode=="no_u_turn" and f==end else 3 if mode=="only_straight_on" and f==end else 4 if mode=="only_u_turn" and f==end else 1 if mode.startswith("only_") else 0
                        rules.append((vias[0],f,end,rule))
        Restrictions().apply_file(str(source))
        db.executemany("INSERT INTO turns VALUES (?,?,?,?)",rules)
        print(f"Restrictions: {len(rules)} node-turns; {len(blocked_ways)} conservatively excluded ways")
        class Graph(osmium.SimpleHandler):
            def __init__(self):
                super().__init__(); self.nodes=[]; self.edges=[];self.names=[]
            def flush(self):
                db.executemany("INSERT OR IGNORE INTO nodes VALUES (?,?,?)",self.nodes)
                db.executemany("INSERT INTO edges VALUES (?,?,?,?,?,?,?,?)",self.edges)
                db.executemany("INSERT OR IGNORE INTO names VALUES (?,?)",self.names)
                db.commit();self.nodes.clear();self.edges.clear();self.names.clear()
            def way(self,w):
                info=road(w.tags)
                if info is None or w.id in blocked_ways:return
                direction,surf,kind=info
                name=w.tags.get("name") or w.tags.get("ref")
                if name: self.names.append((w.id,name[:160]))
                previous=None
                for n in w.nodes:
                    if n.ref in blocked_nodes or not n.location.valid(): previous=None;continue
                    p=(n.ref,round(n.location.lat*1e6),round(n.location.lon*1e6))
                    if previous:
                        a=previous;b=p
                        d=distance((a[1]/1e6,a[2]/1e6),(b[1]/1e6,b[2]/1e6))
                        if d>0 and a[0]!=b[0]:
                            self.nodes.extend((a,b))
                            if direction>=0:self.edges.append((a[0],b[0],w.id,d,surf,kind,b[1],b[2]))
                            if direction<=0:self.edges.append((b[0],a[0],w.id,d,surf,kind,a[1],a[2]))
                    previous=p
                    if len(self.edges)>=50000:self.flush()
        handler=Graph();handler.apply_file(str(source),locations=True,idx="flex_mem");handler.flush()
        finish(db)
    finally:db.close()
    temp.replace(out);print(f"{out}: {out.stat().st_size:,} bytes")
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("source",type=pathlib.Path);p.add_argument("output",type=pathlib.Path);a=p.parse_args();build(a.source,a.output)
