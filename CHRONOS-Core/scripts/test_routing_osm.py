import tempfile, pathlib, sqlite3
from build_routing import build
xml = """<osm version="0.6" generator="routing-test">
<node id="1" lat="2.440" lon="-76.610"/>
<node id="2" lat="2.441" lon="-76.610"/>
<node id="3" lat="2.442" lon="-76.610"/>
<node id="4" lat="2.441" lon="-76.609"/>
<node id="5" lat="2.442" lon="-76.609"/>
<way id="10"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/><tag k="oneway" v="yes"/></way>
<way id="20"><nd ref="2"/><nd ref="3"/><tag k="highway" v="residential"/></way>
<way id="30"><nd ref="2"/><nd ref="4"/><tag k="highway" v="track"/><tag k="surface" v="gravel"/></way>
<way id="40"><nd ref="4"/><nd ref="5"/><tag k="highway" v="residential"/><tag k="access" v="private"/></way>
<relation id="100"><member type="way" ref="10" role="from"/><member type="node" ref="2" role="via"/><member type="way" ref="20" role="to"/><tag k="type" v="restriction"/><tag k="restriction" v="no_left_turn"/></relation>
</osm>"""
with tempfile.TemporaryDirectory() as tmp:
    source=pathlib.Path(tmp)/"fixture.osm"; source.write_text(xml)
    out=pathlib.Path(tmp)/"fixture.routing"; build(source,out)
    with sqlite3.connect(out) as db:
        assert db.execute("SELECT count(*) FROM edges WHERE way=10 AND src=2").fetchone()[0]==0
        assert db.execute("SELECT count(*) FROM edges WHERE way=40").fetchone()[0]==0
        assert db.execute("SELECT surface FROM edges WHERE way=30 LIMIT 1").fetchone()[0]==2
        assert db.execute("SELECT * FROM turns").fetchall()==[(2,10,20,0)]
print("OSM integration: access, one-way, surface and turn restriction OK")
