# Atlas 1.8 — offline road map foundation

Separate development branch; native CHRONOS 1.7 remains unchanged. The generated Colombia.atlas package is a local SQLite database of OSM road geometry. It is not a routing graph and contains no satellite layer. Footpaths and tracks are shown in the same map but do not imply motorcycle access.

Build: the Generate Atlas Colombia workflow downloads the Geofabrik extract, tests the schema, generates the SQLite data, checks integrity, and publishes the database and checksum. Download the artifact, unzip it, place Colombia.atlas in Files on the iPhone, import it in CHRONOS, then send it to the paired Watch. Keep both devices near each other until the watch confirms installation. Atlas works without internet after transfer. The current GPS marker and Explorer's saved point are displayed. Pan by dragging and use the magnifier buttons to change detail.

Known gaps: offline address/POI search, motor-specific routing graph with turn restrictions, recalculation, route traces, satellite/hybrid layers, storage management, and physical-device transfer/battery/large-database performance validation. OSM coverage varies and road access is not inferred from the visual display.

Source and license: © OpenStreetMap contributors, ODbL 1.0, https://www.openstreetmap.org/copyright; Geofabrik Colombia extract. Keep attribution with derived databases. No public map tile bulk downloading.

## 1.10 transfer protocol
Phone sends one 8 MiB logical block at a time, compressed with LZFSE where beneficial, with a SHA-256 of the decoded bytes. The Watch stores a single partial file with an atomic checkpoint and acknowledges each verified block; final publication uses a validated SQLite file replacement. Progress is based on acknowledged bytes plus current system transfer progress; time remaining is estimated from recent acknowledgements, not guaranteed. Pause finishes the active block. Resume retries from the last acknowledged block; duplicate blocks are acknowledged without appending twice. Cancel enqueues cleanup on the Watch, including while disconnected; partial download can also be cleared on the Watch. The installed map is never removed by transfer cancellation. Interrupted temporary imports and uncommitted partial tails are cleaned on startup. Original ZIP/files in the Files app remain user-controlled. Both devices need 1.10 or later for the new protocol. Physical testing of connection loss, reinstallation, space checks, and background scheduling remains necessary.


## AXIORVAN 2.2 — capas y rutas de referencia

El mapa vial Colombia.atlas y el índice Colombia.places no cambian de formato.
Para mostrar imágenes reales sin conexión se pueden importar paquetes MBTiles 1.3
de teselas JPG, PNG o WebP con coordenadas TMS y metadatos de atribución.
Nombres: Colombia.satellite.mbtiles para Satélite/Híbrido y
Colombia.terrain.mbtiles para Relieve. Las capas aparecen solo si están instaladas.
La resolución y cobertura dependen de los datos reales del paquete; no se incluyen
imágenes nacionales en el IPA. Usar fuentes con licencia de redistribución
(p. ej. Copernicus Sentinel y DEM, con atribución y condiciones por producto).
Se admite un paquete de cada tipo y se reemplaza solo ese archivo al importar otro.
No descargar masivamente teselas de servidores que prohíben uso offline.

Para construir un paquete a partir de un GeoTIFF RGB georreferenciado y autorizado,
GDAL permite reproyectar a EPSG:3857 con gdalwarp y crear MBTiles con gdal_translate.
El relieve debe estar previamente renderizado como sombreado del DEM, no importar
alturas brutas como fotografías. Crear pirámides con gdaladdo y agregar metadata
de atribución (fuente, licencia y fecha). Confirmar el tamaño antes de enviar al reloj.
Documentación: https://github.com/mapbox/mbtiles-spec/blob/master/1.3/spec.md

La ruta de referencia se importa como GPX desde el iPhone, se envía al reloj,
y puede seguirse localmente, con distancia aproximada restante sobre el trazado
y aviso de desvío cuando tres posiciones GPS fiables superan el umbral.
No calcula rutas por calles ni instrucciones giro a giro; no une segmentos
separados y puede mostrar un segmento alternativo cercano en rutas que se cruzan.
El archivo de guía se guarda aparte de la bitácora y se puede quitar por dispositivo.
También se pueden exportar los recorridos registrados como GPX.
Pruebas físicas pendientes: instalación, visualización de MBTiles reales,
sincronización de GPX, rendimiento y cobertura GPS durante suspensión.


## AXIORVAN 2.3 — cartografía a color

El nuevo **Colombia.atlas** (formato chronos-atlas-2) reemplaza únicamente el mapa
vial instalado. El lector conserva compatibilidad con el mapa anterior y
Colombia.places sigue siendo válido. No se borran viajes ni odómetro.
El nuevo mapa incluye geometrías OSM de agua, ríos, áreas habitadas, vegetación,
parques y edificios. Se representan superficies declaradas (pavimento, tierra,
grava) y se distingue camino con superficie desconocida de sendero.
Los colores no implican autorización de acceso ni condiciones reales de la vía.
Las geometrías se seleccionan por zoom y área visible con un límite de memoria;
no todos los edificios y accidentes estarán visibles en todos los niveles.
Los modos Calles, Rural, Nocturno y Conducción comparten el motor gráfico.
La corona/zoom permite 8–18. El flujo de datos y las licencias ODbL permanecen.

La generación independiente de relieve usa datos públicos Copernicus GLO-90
(DSM, no fotografía, visualización regional de aproximadamente 100 m por píxel).
El paquete Colombia.terrain.mbtiles se importa solo si se desea esa capa.
El polígono rectangular de cobertura incluye áreas alrededor de Colombia.
La cartografía satelital detallada todavía requiere adquirir/procesar un mosaico
con licencia adecuada. No se inventan imágenes ni se descargan teselas prohibidas.
La navegación GPX sigue disponible; el cálculo de ruta por calles y sus
restricciones de circulación todavía requiere integrar un motor de ruteo.
