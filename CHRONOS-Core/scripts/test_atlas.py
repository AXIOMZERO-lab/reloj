import sqlite3
import tempfile
from pathlib import Path
from build_atlas import create, finish, project, segments, TILE

with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "fixture.atlas"
    with sqlite3.connect(path) as db:
        create(db, "Test")
        a = project(2.44, -76.61)
        b = project(2.441, -76.609)
        rows = list(segments(a, b, 4))
        assert rows and all(r[2] == 4 for r in rows)
        db.executemany("INSERT INTO roads VALUES (?,?,?,?,?,?,?)", rows)
        assert finish(db) == len(rows)
        assert db.execute("SELECT value FROM atlas_meta WHERE key='format'").fetchone()[0] == "chronos-atlas-1"
        assert db.execute("SELECT kind FROM roads WHERE tx=? AND ty=?", (a[0]//TILE,a[1]//TILE)).fetchone() == (4,)
        assert len(list(segments((TILE-1,TILE-1),(TILE+1,TILE+1),1))) == 4
        assert list(segments(a,a,1)) == []
        assert project(0,0) == (1<<23,1<<23)
    print("Atlas package geometry, metadata, SQLite integrity and tile query OK")
