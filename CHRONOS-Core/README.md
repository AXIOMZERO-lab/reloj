# CHRONOS Core 1.0 — Fase 1

Prueba nativa de instalación iOS + watchOS. No requiere HealthKit, App Groups,
WidgetKit ni una extensión WatchKit. El código usa SwiftUI, CoreLocation y
WatchConnectivity.

## Compilar desde Windows

1. Crea un repositorio privado vacío en GitHub y coloca todos estos archivos en
   su raíz, incluida la carpeta oculta .github. No subas credenciales.
2. Ve a Actions > Build CHRONOS Core. Si no arrancó por el push, pulsa Run workflow.
3. Cuando finalice correctamente, descarga el artefacto CHRONOS-unsigned y extrae
   CHRONOS-unsigned.ipa.

Se usa macos-15 con Xcode 16.4 (SDK anterior a la incidencia de embebido de
Xcode 26), deployment target iOS 17 y watchOS 10. Esto no confirma compatibilidad
de instalación con versiones posteriores de los sistemas ni firma gratuita.
El proyecto se genera en CI por XcodeGen; no se guarda un .xcodeproj.
La compilación falla si el producto no incluye Watch/CHRONOSWatch.app o faltan
los binarios y metadatos esperados. No se modifica el paquete para ocultar fallos.

## Prueba física

Usar el IPA sin firmar en Sideloadly 0.80 con Anisette Local y Apple ID Sideload.
No se requiere una cuenta de pago para intentar la prueba, aunque el soporte
gratuito de watchOS en Sideloadly no está confirmado. No revocar certificados
sin revisar el impacto. No compartir contraseñas, 2FA, identificadores, registros
de emparejamiento o logs sin anonimizar.

La prueba se considera superada solo si las dos apps abren en sus dispositivos,
se observa el permiso GPS y el ping del reloj recibe Pong del teléfono
(cuando WCSession.isReachable sea verdadero). El GPS funciona en primer plano,
no como seguimiento continuo en segundo plano. Haz las pruebas detenido, no
manejando.

Si falla, conservar el error exacto y señalar si fue en CI, autenticación,
aprovisionamiento, instalación iPhone, instalación Watch o inicio de la app.
No repetir una operación fallida indiscriminadamente.
