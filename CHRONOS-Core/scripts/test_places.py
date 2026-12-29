import sqlite3
from build_places import create, finish, insert, row, normalize, kind
from build_atlas import project, TILE

db=sqlite3.connect(":memory:")
create(db,"Test")
a=project(2.44,-76.61)
b=project(4.71,-74.07)
insert(db,[row("Calle Bolívar",3,a),row("Calle Bolívar",3,a),row("Bogotá",1,b),row("Gasolinera",4,a)])
assert finish(db)==3
assert normalize("BOLÍVAR")=="bolivar"
assert kind({"amenity":"fuel"})==4
assert db.execute("SELECT name FROM places WHERE search >= ? AND search < ?",("calle bolivar","calle bolivar\U0010ffff")).fetchone()==("Calle Bolívar",)
assert db.execute("SELECT count(*) FROM places WHERE tx=? AND ty=?",(a[0]//TILE,a[1]//TILE)).fetchone()[0]==2
assert db.execute("SELECT value FROM atlas_meta WHERE key='format'").fetchone()[0]=="chronos-places-1"
print("Places schema, normalization, duplicate protection, search and spatial index OK")
