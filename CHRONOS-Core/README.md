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

## Moto (candidato Fusion)

Tablero compacto con rotación de 0, 90, 180 y 270 grados persistida, configuración en reposo, velocidad con precisión validada, inclinación experimental calculada con GPS y viento meteorológico opcional (Open-Meteo, desactivado inicialmente; ubicación redondeada con consentimiento). Sin dato válido se muestra una raya; la inclinación no es el ángulo real de la moto. Guarda un punto de recuperación de sesión cada cinco segundos y al pausar; sincroniza resúmenes con confirmación del iPhone. GPS en primer plano, no se garantiza captura continua. No consultar en marcha. Las pruebas de cálculos se ejecutan en CI antes de compilar; la revisión física y visual sigue pendiente. No incorpora nuevos entitlements.

## Pulse 1.2 — candidato modular

Menú nativo de cuatro módulos operativos: Moto, Explorer, Bitácora, Entorno (meteorología opt-in y sensores locales). No hay pantallas simuladas de módulos futuros. PULSE reemplaza solamente la capa de presentación Moto: inclinómetro basado en estimación GPS, cuatro orientaciones con layout independiente, controles compactos, métricas reales, sin cambio de la lógica de adquisición, guardado o firma. Configuración persistente: cinco paletas, escala general de 85–120% y tamaño de velocímetro de 80–125%, tema día/noche/automático por horario local, intensidad cromática nocturna, módulo de arranque, rotación Moto, visibilidad de inclinación y viento. Auto noche predeterminado si se elige, 18:00–06:00; se actualiza cada minuto y al reactivar. No controla brillo del sistema ni su hora. Menú/acceso a ajustes bloqueados durante sesión Moto o velocidad detectada; configurar únicamente en reposo. Se preserva consentimiento meteorológico y sesiones al restaurar apariencia. Se mantiene la misma identidad de paquete; 1.1 permanece en chronos-fusion.

Pruebas automatizadas: cálculos existentes y horario nocturno con cruce de medianoche. Validación en dispositivo: menú, todos los módulos, ajustes persistentes, cuatro rotaciones, tamaños extremos, contraste nocturno, GPS sin datos, registro y sincronización. No se garantiza seguimiento con pantalla apagada.

## Access 1.3 — candidato Siri / Atajos

Rama independiente de Pulse 1.2. Siete App Shortcuts nativos dentro del target watchOS, sin extensión adicional, App Groups, HealthKit ni modificación de la cadena de firma: Menú CHRONOS, Abrir Moto, Abrir Explorer, Abrir Bitácora, Abrir Entorno, Modo nocturno y Modo diurno. Se ejecutan en el reloj, no mediante un atajo remoto del iPhone. Idioma de desarrollo español. Las frases concretas se incluyen en ChronosIntents.swift y aparecen en Configuración. Compatibilidad de apertura en primer plano para watchOS 10–11 y modos modernos en watchOS 26. Buzón local de un solo uso con caducidad, consumo al abrir y reactivar la UI. No inicia, detiene ni borra recorridos; navegación bloqueada si se detecta movimiento, sesión activa conserva Moto; cambios de día/noche solo alteran la apariencia y son persistentes. No se expone ningún intent de entrenamiento falso para el botón de acción. No se promete ejecutar en pantalla apagada o/ni que el sistema muestre los atajos antes de verificación real con WatchBridge.

CI exige pruebas de telemetría, horario y enrutamiento, binario watchOS embebido y metadatos compilados de App Intents no vacíos. Verificación física: actualizar sin borrar Pulse; abrir Atajos en el reloj, buscar CHRONOS, probar Menú CHRONOS y Abrir Moto, asignar atajo existente en Configuración > Botón de acción > Atajo, decir frases exactas en Siri en español, comprobar que navegación no interrumpe un recorrido y que día/noche conserva preferencias. Comprobar también condición GPS sin fix. Si no aparece en iPhone, no intentar controlar el reloj mediante la app del teléfono: App Shortcuts de watchOS pertenecen al dispositivo. Los límites de Weather, GPS en primer plano y cuenta gratuita permanecen.

## Ride 1.4 — candidato de registro sin internet

Hereda Access 1.3 (compilada) y conserva PULSE/menú/preferencias, bundle IDs, firma, consentimiento meteorológico y almacenamiento compatible. Añade modo location de fondo en Info.plist watchOS y activa allowsBackgroundLocationUpdates únicamente con viaje iniciado por el usuario, permiso y clave válidos; se desactiva al finalizar/revocar. El GPS continúa solicitado al bajar muñeca; el sistema puede suspender o interrumpir. Los sensores de orientación/presión se suspenden al ir al fondo. Se guarda resumen local aun sin datos; no transmite coordenadas a terceros salvo opción meteorológica existente. Las lecturas de velocidad se etiquetan GPS, aproximada, por distancia o última lectura (máximo 8 s). No se convierte una falta de datos en 0; no se usa estimación posicional o caché para máxima/media. Media ponderada de lecturas GPS directas; máxima de directas de buena calidad; inclinación media absoluta solo de giros estimables, no de toda la conducción. Cobertura de velocidad = segundos con pares de lecturas directas válidas divididos por tiempo total del viaje; niega interpolación de intervalos >10 s. Distancia/ascent conservan filtro de posición; no se inventan datos faltantes. Checkpoint también desde callbacks. Bitácora todos los recorridos en Watch y iPhone, datos anteriores siguen legibles. No garantiza GPS continuo sin prueba física, ubicación exacta o frecuencia de sensor, ni meteorología sin conexión. Prueba a pie y estacionaria antes de montar; no manipular reloj conduciendo.
