"""Integration test with an actual OSM XML import, including a multipolygon hole."""
import pathlib,sqlite3,tempfile
from build_atlas_v2 import build
xml="""<osm version="0.6" generator="fixture">
<node id="1" lat="2.44" lon="-76.61"/><node id="2" lat="2.441" lon="-76.61"/>
<node id="3" lat="2.441" lon="-76.609"/><node id="4" lat="2.44" lon="-76.609"/>
<node id="5" lat="2.4402" lon="-76.6098"/><node id="6" lat="2.4403" lon="-76.6098"/>
<node id="7" lat="2.4403" lon="-76.6097"/><node id="8" lat="2.4402" lon="-76.6097"/>
<way id="11"><nd ref="1"/><nd ref="2"/><tag k="highway" v="track"/><tag k="surface" v="gravel"/></way>
<way id="12"><nd ref="1"/><nd ref="4"/><tag k="waterway" v="stream"/></way>
<way id="13"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/></way>
<way id="14"><nd ref="5"/><nd ref="6"/><nd ref="7"/><nd ref="8"/><nd ref="5"/></way>
<relation id="21"><member type="way" ref="13" role="outer"/><member type="way" ref="14" role="inner"/><tag k="type" v="multipolygon"/><tag k="natural" v="water"/></relation>
</osm>"""
with tempfile.TemporaryDirectory() as d:
    source=pathlib.Path(d)/"test.osm"
    target=pathlib.Path(d)/"test.atlas"
    source.write_text(xml)
    build(source,target,"Fixture")
    with sqlite3.connect(target) as db:
        assert db.execute("SELECT surface FROM roads").fetchone()==(2,)
        assert db.execute("SELECT count(*) FROM features WHERE kind=3").fetchone()==(1,)
        assert db.execute("SELECT count(*) FROM features WHERE kind=5").fetchone()==(1,)
        assert db.execute("SELECT substr(geometry,1,4) FROM features WHERE kind=3").fetchone()[0]==b"\x02\0\0\0"
print("OSM integration: true gravel road, stream, water polygon with hole OK")
