# Atlas 1.8 — offline road map foundation

Separate development branch; native CHRONOS 1.7 remains unchanged. The generated Colombia.atlas package is a local SQLite database of OSM road geometry. It is not a routing graph and contains no satellite layer. Footpaths and tracks are shown in the same map but do not imply motorcycle access.

Build: the Generate Atlas Colombia workflow downloads the Geofabrik extract, tests the schema, generates the SQLite data, checks integrity, and publishes the database and checksum. Download the artifact, unzip it, place Colombia.atlas in Files on the iPhone, import it in CHRONOS, then send it to the paired Watch. Keep both devices near each other until the watch confirms installation. Atlas works without internet after transfer. The current GPS marker and Explorer's saved point are displayed. Pan by dragging and use the magnifier buttons to change detail.

Known gaps: offline address/POI search, motor-specific routing graph with turn restrictions, recalculation, route traces, satellite/hybrid layers, storage management, and physical-device transfer/battery/large-database performance validation. OSM coverage varies and road access is not inferred from the visual display.

Source and license: © OpenStreetMap contributors, ODbL 1.0, https://www.openstreetmap.org/copyright; Geofabrik Colombia extract. Keep attribution with derived databases. No public map tile bulk downloading.
