# CHRONOS Fusion 1.1

Evolución de CHRONOS Core 1.0, preservada en la rama chronos-core. Dos targets,
mismos identificadores y ningún permiso HealthKit, App Groups o WidgetKit.

- Mobility: velocidad GPS, precisión, distancia y altitud. Sesiones con tiempo activo y máxima.
- Explorer: rumbo de brújula o GPS, altitud, presión en hPa, coordenadas y un punto de referencia local.
- Bitácora: resúmenes locales y transferencia de sesiones al iPhone con WatchConnectivity.
- Sincronización diferida y deduplicación por UUID. El botón Ping sigue disponible.

La sesión GPS solo cuenta intervalos en primer plano. Se pausa al pasar a segundo plano.
No se guardan trazas GPX ni se transmiten coordenadas. El punto de referencia queda en el reloj.
Los sensores se detienen al salir de la aplicación. Los guiones indican datos no disponibles.

Compila con GitHub Actions en macos-26-intel y el mismo XcodeGen que Core.
Descarga el artefacto CHRONOS-Fusion-1.1-unsigned, extrae el IPA y usa WatchBridge
con el mismo Apple ID y certificado válido, evitando revocaciones innecesarias.
Valida las pantallas, brújula, altímetro, recorrido y sincronización en el reloj.
No usar la interfaz mientras se conduce. La instalación no implica que todos los sensores estén verificados.

La versión estable anterior sigue disponible en chronos-core.
