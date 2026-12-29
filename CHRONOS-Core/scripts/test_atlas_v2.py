import sqlite3,struct,sys
from build_atlas_v2 import create,finish,feature_row,insert_feature,surface,area_kind
from build_atlas import segments

db=sqlite3.connect(sys.argv[1] if len(sys.argv)>1 else ":memory:")
create(db,"Fixture")
assert surface({"highway":"track","surface":"gravel"})==2
assert surface({"highway":"track"})==4
assert surface({"highway":"path","surface":"paved"})==3
assert surface({"highway":"residential"})==0
assert surface({"highway":"secondary","surface":"asphalt"})==1
assert area_kind({"natural":"water"})==3 and area_kind({"building":"yes"})==6
ring=[(100,100),(110,100),(110,110),(100,110),(100,100)]
hole=[(102,102),(104,102),(104,104),(102,104),(102,102)]
row=feature_row(3,[ring,hole])
assert struct.unpack_from("<I",row[3])[0]==2
insert_feature(db,row)
insert_feature(db,feature_row(5,[[(100,150),(120,150)]]))
db.executemany("INSERT INTO roads VALUES (?,?,?,?,?,?,?,?)",[(*r,2) for r in segments((100,100),(150,150),3)])
assert finish(db)==(1,2)
assert db.execute("SELECT kind FROM feature_bounds b JOIN features f USING(id) WHERE b.minx<=105 AND b.maxx>=105 AND b.miny<=105 AND b.maxy>=105").fetchall()==[(3,)]
assert db.execute("SELECT value FROM atlas_meta WHERE key='format'").fetchone()[0]=="chronos-atlas-2"
assert db.execute("SELECT surface FROM roads").fetchone()[0]==2
print("Atlas v2: road surfaces, area holes, waterways, spatial query and SQLite integrity OK")
