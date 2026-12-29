#!/usr/bin/env python3
"""Colored Atlas v2: roads, genuine surfaces, land, waterways, structures.
Legacy XYZ coordinates and the roads table remain compatible with Atlas viewers.
All data comes from the public OSM extract; no public tile scraping."""
import argparse
import pathlib
import sqlite3
import struct
from build_atlas import create as create_base, finish as finish_base, project, segments, CLASSES

HARD = {"paved","asphalt","concrete","concrete:plates","concrete:lanes","paving_stones","sett","cobblestone","unhewn_cobblestone","chipseal","metal","wood"}
SOFT = {"unpaved","gravel","fine_gravel","compacted","ground","dirt","earth","mud","sand","grass","grass_paver","pebblestone","rock","clay","laterite"}
TRAILS = {"path","footway","cycleway","pedestrian","steps","bridleway"}

def surface(tags):
    highway=tags.get("highway")
    if highway in TRAILS: return 3
    s=tags.get("surface")
    if s in HARD: return 1
    if s in SOFT: return 2
    if highway=="track": return 4
    return 0

def create(db,region):
    create_base(db,region)
    db.executescript("""
        UPDATE atlas_meta SET value='chronos-atlas-2' WHERE key='format';
        ALTER TABLE roads ADD COLUMN surface INTEGER NOT NULL DEFAULT 0 CHECK(surface BETWEEN 0 AND 4);
        CREATE TABLE features(id INTEGER PRIMARY KEY, kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 6),
            minzoom INTEGER NOT NULL, weight INTEGER NOT NULL, geometry BLOB NOT NULL);
        CREATE VIRTUAL TABLE feature_bounds USING rtree_i32(id,minx,maxx,miny,maxy);
    """)
    db.commit()

# 1 vegetation, 2 park, 3 water area, 4 built area, 5 waterways, 6 buildings.
def area_kind(t):
    if t.get("building") not in (None,"no"): return 6
    if t.get("natural") in ("water","wetland","bay") or t.get("waterway")=="riverbank" or t.get("landuse") in ("reservoir","basin"): return 3
    if t.get("leisure") in ("park","garden","nature_reserve","golf_course","recreation_ground") or t.get("landuse") in ("recreation_ground","village_green"): return 2
    if t.get("natural") in ("wood","scrub","grassland","heath") or t.get("landuse") in ("forest","grass","meadow","farmland","orchard","plantation"): return 1
    if t.get("landuse") in ("residential","commercial","industrial","retail","institutional"): return 4
    return None

def clean_points(nodes):
    # Quantized projected coordinates; discard consecutive duplicates only.
    out=[]
    for n in nodes:
        if not n.location.valid(): return []
        p=project(n.location.lat,n.location.lon)
        if not out or p!=out[-1]: out.append(p)
    return out

def reduce_ring(points,limit=10000):
    # Retain endpoints and all small geometry; sample exceptionally large rings.
    if len(points)<=limit: return points
    step=(len(points)+limit-1)//limit
    result=points[::step]
    if result[-1]!=points[-1]: result.append(points[-1])
    return result

def feature_row(kind,rings):
    closed=kind!=5
    rings=[reduce_ring(r) for r in rings if len(r)>=(4 if closed else 2)]
    if not rings: return None
    points=[p for ring in rings for p in ring]
    if len(points)>25000: return None
    xs,ys=zip(*points)
    minx,maxx,miny,maxy=min(xs),max(xs),min(ys),max(ys)
    width,height=maxx-minx,maxy-miny
    if closed and (width<1 or height<1): return None
    # Approximate screen relevance by bounding size; no feature is invented.
    weight=max(1,width*height if closed else max(width,height))
    if kind==6: zoom=16
    elif kind==5: zoom=11 if max(width,height)>=500 else 14
    elif kind==4: zoom=13 if weight>=2000 else 15
    else: zoom=9 if weight>=100000 else 12 if weight>=6000 else 15
    data=bytearray(struct.pack("<I",len(rings)))
    for ring in rings:
        data.extend(struct.pack("<I",len(ring)))
        for x,y in ring: data.extend(struct.pack("<II",x,y))
    return kind,zoom,weight,bytes(data),minx,maxx,miny,maxy

def insert_feature(db,row):
    if row is None: return
    k,z,w,blob,*bounds=row
    i=db.execute("INSERT INTO features(kind,minzoom,weight,geometry) VALUES (?,?,?,?)",(k,z,w,blob)).lastrowid
    db.execute("INSERT INTO feature_bounds VALUES (?,?,?,?,?)",(i,*bounds))

def finish(db):
    db.execute("CREATE INDEX features_kind ON features(kind,minzoom)")
    count=db.execute("SELECT count(*) FROM features").fetchone()[0]
    if not count: raise RuntimeError("No map features found")
    db.execute("INSERT INTO atlas_meta VALUES ('features',?)",(str(count),))
    n=finish_base(db)
    return n,count

def build(source,out,region):
    import osmium
    temp=out.with_suffix(".building")
    temp.unlink(missing_ok=True)
    db=sqlite3.connect(temp)
    try:
        create(db,region)
        class Extract(osmium.SimpleHandler):
            def __init__(self):
                super().__init__()
                self.batch=[]
                self.count=0
            def flush(self):
                if self.batch:
                    db.executemany("INSERT INTO roads VALUES (?,?,?,?,?,?,?,?)",self.batch)
                    self.batch.clear()
                db.commit()
            def feature(self,row):
                insert_feature(db,row)
                self.count+=1
                if self.count%10000==0: self.flush()
            def way(self,w):
                k=CLASSES.get(w.tags.get("highway"))
                if k is not None and w.tags.get("area")!="yes":
                    last=None
                    material=surface(w.tags)
                    for n in w.nodes:
                        if not n.location.valid(): last=None; continue
                        p=project(n.location.lat,n.location.lon)
                        if last is not None:
                            self.batch.extend((*row,material) for row in segments(last,p,k))
                        last=p
                        if len(self.batch)>=50000: self.flush()
                if w.tags.get("waterway") in ("river","stream","canal","ditch","drain") and w.tags.get("tunnel") not in ("yes","culvert"):
                    self.feature(feature_row(5,[clean_points(w.nodes)]))
            def area(self,a):
                k=area_kind(a.tags)
                if k is None: return
                for outer in a.outer_rings():
                    ring=clean_points(outer)
                    if not ring: continue
                    holes=[clean_points(inner) for inner in a.inner_rings(outer)]
                    self.feature(feature_row(k,[ring,*holes]))
        handler=Extract()
        handler.apply_file(str(source),locations=True,idx="flex_mem")
        handler.flush()
        n,count=finish(db)
        print(f"{n:,} road segments, {count:,} geographic features")
    finally:
        db.close()
    temp.replace(out)
    print(f"{out}: {out.stat().st_size:,} bytes")

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("pbf",type=pathlib.Path)
    p.add_argument("output",type=pathlib.Path)
    p.add_argument("--region",default="Colombia")
    a=p.parse_args(); build(a.pbf,a.output,a.region)
