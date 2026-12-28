#!/usr/bin/env python3
"""Build a local CHRONOS vector road package from a licensed OSM extract."""
import argparse
import math
import pathlib
import sqlite3
from datetime import datetime, timezone

WORLD = 1 << 24
TILE = 4096
CLASSES = {
    "motorway": 1, "motorway_link": 1, "trunk": 1, "trunk_link": 1,
    "primary": 2, "primary_link": 2, "secondary": 2, "secondary_link": 2,
    "tertiary": 3, "tertiary_link": 3, "unclassified": 3,
    "residential": 4, "living_street": 4, "service": 4, "road": 4,
    "track": 5, "path": 5, "footway": 5, "cycleway": 5, "pedestrian": 5,
    "steps": 5, "bridleway": 5,
}

def project(lat, lon):
    lat = math.radians(max(-85.05112878, min(85.05112878, lat)))
    return (round((lon + 180) / 360 * WORLD),
            round((1 - math.asinh(math.tan(lat)) / math.pi) / 2 * WORLD))

def segments(a, b, kind):
    if a == b:
        return
    x1, y1 = a
    x2, y2 = b
    for tx in range(min(x1, x2)//TILE, max(x1, x2)//TILE+1):
        for ty in range(min(y1, y2)//TILE, max(y1, y2)//TILE+1):
            yield tx, ty, kind, x1, y1, x2, y2

def create(db, region):
    db.executescript("""
        PRAGMA journal_mode=DELETE;
        PRAGMA synchronous=OFF;
        CREATE TABLE atlas_meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE roads(tx INTEGER NOT NULL, ty INTEGER NOT NULL,
            kind INTEGER NOT NULL CHECK(kind BETWEEN 1 AND 5),
            x1 INTEGER NOT NULL, y1 INTEGER NOT NULL, x2 INTEGER NOT NULL, y2 INTEGER NOT NULL);
    """)
    db.executemany("INSERT INTO atlas_meta VALUES (?,?)", [
        ("format", "chronos-atlas-1"), ("region", region),
        ("source", "OpenStreetMap contributors, Geofabrik"),
        ("license", "ODbL 1.0 https://www.openstreetmap.org/copyright"),
        ("created_utc", datetime.now(timezone.utc).isoformat()),
    ])
    db.commit()

def finish(db):
    db.execute("CREATE INDEX roads_cell ON roads(tx,ty,kind)")
    db.commit()
    if db.execute("PRAGMA quick_check").fetchone()[0] != "ok":
        raise RuntimeError("Invalid SQLite output")
    count = db.execute("SELECT count(*) FROM roads").fetchone()[0]
    if not count:
        raise RuntimeError("No roads found")
    db.execute("INSERT INTO atlas_meta VALUES ('segments',?)", (str(count),))
    db.commit()
    return count

def build(source, out, region):
    import osmium
    temp = out.with_suffix(".building")
    if temp.exists():
        temp.unlink()
    db = sqlite3.connect(temp)
    try:
        create(db, region)
        class Extract(osmium.SimpleHandler):
            def __init__(self):
                super().__init__()
                self.batch = []
            def flush(self):
                if self.batch:
                    db.executemany("INSERT INTO roads VALUES (?,?,?,?,?,?,?)", self.batch)
                    db.commit()
                    self.batch.clear()
            def way(self, w):
                kind = CLASSES.get(w.tags.get("highway"))
                if kind is None:
                    return
                last = None
                for node in w.nodes:
                    if not node.location.valid():
                        last = None
                        continue
                    point = project(node.lat, node.lon)
                    if last is not None:
                        self.batch.extend(segments(last, point, kind))
                    last = point
                    if len(self.batch) >= 50_000:
                        self.flush()
        handler = Extract()
        handler.apply_file(str(source), locations=True, idx="flex_mem")
        handler.flush()
        count = finish(db)
        print(f"{count:,} tile segments")
    finally:
        db.close()
    temp.replace(out)
    print(f"{out}: {out.stat().st_size:,} bytes")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("pbf", type=pathlib.Path)
    parser.add_argument("output", type=pathlib.Path)
    parser.add_argument("--region", default="Colombia")
    args = parser.parse_args()
    build(args.pbf, args.output, args.region)
