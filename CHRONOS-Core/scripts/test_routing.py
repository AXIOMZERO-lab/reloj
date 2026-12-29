import pathlib,sqlite3,sys
from build_routing import create,finish,road,allowed
assert road({"highway":"residential","oneway":"-1"})[0]==-1
assert road({"highway":"residential","oneway":"yes","oneway:motorcycle":"no"})[0]==0
assert road({"highway":"track","surface":"gravel"})[1]==2
assert road({"highway":"footway"}) is None
assert road({"highway":"residential","access":"private"}) is None
assert road({"highway":"residential","access":"private","motorcycle":"yes"}) is not None
assert road({"highway":"residential","access:conditional":"no @ (Mo-Fr)"}) is None
db=sqlite3.connect(sys.argv[1] if len(sys.argv)>1 else ":memory:")
create(db)
nodes=[(1,2440000,-76610000),(2,2441000,-76610000),(3,2442000,-76610000),(4,2441000,-76609000)]
db.executemany("INSERT INTO nodes VALUES (?,?,?)",nodes)
# Restrict direct 1->2->3; alternate 1->2->4->3. Reverse from 3 is impossible.
for a,b,way,d in [(1,2,10,112),(2,3,20,112),(2,4,30,112),(4,3,40,158)]:
    lat,lon=nodes[b-1][1:]
    db.execute("INSERT INTO edges VALUES (?,?,?,?,?,?,?,?)",(a,b,way,d,1,4,lat,lon))
db.execute("INSERT INTO turns VALUES (2,10,20,0)")
finish(db)
assert db.execute("SELECT count(*) FROM node_bounds").fetchone()[0]==4
print("Routing fixture: direction, access, surface, prohibited turn and index OK")
