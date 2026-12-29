import pathlib,sqlite3,sys
ATTR="© DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved."
path=pathlib.Path(sys.argv[1])
with sqlite3.connect(path) as db:
    db.execute("DELETE FROM metadata WHERE name IN ('attribution','name','description')")
    db.executemany("INSERT INTO metadata(name,value) VALUES (?,?)",[
        ("attribution",ATTR),("name","Colombia · Copernicus GLO-90"),
        ("description","Colorized elevation and shaded relief from the 90m Copernicus DSM, rendered at regional resolution; contains surrounding territory.")
    ])
    count,zmin,zmax=db.execute("SELECT count(*),min(zoom_level),max(zoom_level) FROM tiles").fetchone()
    if count<100 or zmax<9 or db.execute("PRAGMA quick_check").fetchone()[0]!="ok": raise RuntimeError("Invalid terrain package")
    db.execute("DELETE FROM metadata WHERE name IN ('minzoom','maxzoom')")
    db.executemany("INSERT INTO metadata(name,value) VALUES (?,?)",[("minzoom",str(zmin)),("maxzoom",str(zmax))])
    print(f"{count} raster tiles, zooms {zmin}–{zmax}; {path.stat().st_size} bytes")
path.with_name("TERRAIN-ATTRIBUTION.txt").write_text(ATTR+"\nSource: https://registry.opendata.aws/copernicus-dem/\nLicence: https://copernicus-dem-90m.s3.amazonaws.com/readme.html\nModified: elevation colorization and hillshade; no satellite photography.\n",encoding="utf-8")
