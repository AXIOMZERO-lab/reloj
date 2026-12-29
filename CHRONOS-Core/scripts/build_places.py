#!/usr/bin/env python3
"""Generate an independent national street/POI index from public OSM data."""
import argparse
import pathlib
import sqlite3
import unicodedata
from datetime import datetime, timezone
from build_atlas import project, CLASSES, TILE

def normalize(value):
    return "".join(c for c in unicodedata.normalize("NFD", value.lower())
                   if unicodedata.category(c) != "Mn").strip()

def create(db, region):
    db.executescript("""
        PRAGMA journal_mode=DELETE;
        PRAGMA synchronous=OFF;
        CREATE TABLE atlas_meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE places(id INTEGER PRIMARY KEY, name TEXT NOT NULL, search TEXT NOT NULL,
          kind INTEGER NOT NULL, x INTEGER NOT NULL, y INTEGER NOT NULL,
          tx INTEGER NOT NULL, ty INTEGER NOT NULL, UNIQUE(search,kind,tx,ty,x,y));
    """)
    db.executemany("INSERT INTO atlas_meta VALUES (?,?)", [
        ("format", "chronos-places-1"), ("region", region),
        ("source", "OpenStreetMap contributors, Geofabrik"),
        ("license", "ODbL 1.0 https://www.openstreetmap.org/copyright"),
        ("created_utc", datetime.now(timezone.utc).isoformat())
    ])

def row(name, kind, xy):
    x,y = xy
    name = name.strip()[:160]
    if not name: return None
    # Snap street-label anchors to 100m cells to limit repetitions.
    if kind in (2,3):
        x,y = x//48*48, y//48*48
    return name, normalize(name), kind, x,y,x//TILE,y//TILE

def insert(db, rows):
    db.executemany("INSERT OR IGNORE INTO places(name,search,kind,x,y,tx,ty) VALUES (?,?,?,?,?,?,?)", rows)

def finish(db):
    db.execute("CREATE INDEX places_cell ON places(tx,ty,kind)")
    db.execute("CREATE INDEX places_search ON places(search)")
    count = db.execute("SELECT count(*) FROM places").fetchone()[0]
    if not count: raise RuntimeError("No places found")
    db.execute("INSERT INTO atlas_meta VALUES ('places',?)", (str(count),))
    db.commit()
    if db.execute("PRAGMA quick_check").fetchone()[0] != "ok":
        raise RuntimeError("Invalid index")
    return count

POI = {"fuel":4, "parking":5, "hospital":6, "clinic":6,
       "restaurant":7, "cafe":7, "pharmacy":6, "police":8,
       "motorcycle_repair":9, "car_repair":9, "motorcycle":9}
def kind(tags):
    if tags.get("place") in ("city","town","village","hamlet","suburb","neighbourhood"):
        return 1
    h = CLASSES.get(tags.get("highway"))
    if h: return 2 if h <= 2 else 3
    return POI.get(tags.get("amenity")) or POI.get(tags.get("shop")) or (10 if tags.get("tourism") else None)

def build(source, out, region):
    import osmium
    temp = out.with_suffix(".building")
    temp.unlink(missing_ok=True)
    db = sqlite3.connect(temp)
    try:
        create(db, region)
        class Extract(osmium.SimpleHandler):
            def __init__(self):
                super().__init__(); self.batch=[]
            def flush(self):
                insert(db, self.batch); db.commit(); self.batch.clear()
            def add(self, tags, xy, k):
                name = tags.get("name") or (tags.get("ref") if k in (2,3) else None)
                if not name and k >= 4:
                    name = {4:"Gasolinera",5:"Estacionamiento",6:"Salud",7:"Restaurante",8:"Policía",9:"Taller",10:"Turismo"}[k]
                if not name: return
                item = row(name,k,xy)
                if item: self.batch.append(item)
                if len(self.batch)>=20000: self.flush()
            def node(self,n):
                k=kind(n.tags)
                if k and k not in (2,3) and n.location.valid():
                    self.add(n.tags, project(n.location.lat,n.location.lon),k)
            def way(self,w):
                k=kind(w.tags)
                if not k: return
                points=[project(n.location.lat,n.location.lon) for n in w.nodes if n.location.valid()]
                if not points: return
                self.add(w.tags, points[len(points)//2],k)
        handler=Extract()
        handler.apply_file(str(source), locations=True, idx="flex_mem")
        handler.flush()
        print(f"{finish(db):,} places")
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
