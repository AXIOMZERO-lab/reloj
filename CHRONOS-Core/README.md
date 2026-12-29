# AXIORVAN 2.0 — movilidad y exploración

Apple Watch: Moto, Explorer, Atlas, Bitácora, Entorno. iPhone: panel de viajes, trazados GPS, mapa local y mantenimiento. Los identificadores internos, la URL chronos-module y los targets CHRONOS/CHRONOSWatch se mantienen por compatibilidad con WatchBridge y las instalaciones existentes.

## Instalación
Descarga el artefacto AXIORVAN-2.0-unsigned de la compilación aprobada de chronos-atlas. Extrae el IPA y actualiza con el mismo equipo de firma sin desinstalar. El mapa de Colombia se conserva si iOS/watchOS permite la actualización in situ.

## Validación física
- Verifica menú, tema, escala, modo nocturno, rotación y corona digital de Atlas.
- Activa Registro auto en Moto si lo deseas. Detecta desplazamiento sostenido mientras Moto está abierto; no promete arrancar desde una app cerrada ni detectar inequívocamente una motocicleta. Las pausas breves no finalizan la sesión.
- Registra un recorrido con pantalla apagada, comprueba distancia, velocidades y cobertura GPS. Revisa el trazado en iPhone y la sincronización sin red celular.
- Calibra el odómetro con una lectura real y configura intervalos de mantenimiento según tu manual.
- Comprueba que borrar un viaje elimina el trazado, no reduce el odómetro acumulado y no borra el mapa.
- Atajos: busca AXIORVAN en el reloj. Las clases de intents existentes conservan su identidad interna.

El paquete de mapas permanece independiente de la aplicación. No hay HealthKit, servicios de pago ni App Groups.
