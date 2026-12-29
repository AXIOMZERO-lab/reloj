import sqlite3
import sys
import zlib
import struct
from pathlib import Path
path=Path(sys.argv[1])
def chunk(kind,data):
    return struct.pack(">I",len(data))+kind+data+struct.pack(">I",zlib.crc32(kind+data)&0xffffffff)
png=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",1,1,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b"\0\xff\x00\x00"))+chunk(b"IEND",b"")
with sqlite3.connect(path) as db:
    db.executescript("CREATE TABLE metadata(name TEXT,value TEXT); CREATE TABLE tiles(zoom_level INTEGER,tile_column INTEGER,tile_row INTEGER,tile_data BLOB); CREATE INDEX tile_index ON tiles(zoom_level,tile_column,tile_row)")
    db.executemany("INSERT INTO metadata VALUES (?,?)",[("name","Test"),("format","png"),("attribution","Synthetic test"),("minzoom","0"),("maxzoom","0")])
    db.execute("INSERT INTO tiles VALUES (0,0,0,?)",(png,))
