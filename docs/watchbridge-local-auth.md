# WatchBridge: investigacion de autenticacion local (2026-12-26)

## Estado y alcance

- WatchBridge R2: build verificado, pruebas offline 186/186; prueba real del usuario: GrandSlam -29004 antes de 2FA.
- El error ocurre tambien en otros clientes; no sabemos si una biblioteca nativa evitara el problema de compatibilidad.
- No se repetiran intentos de login ni se cambiaran identidades de dispositivo. No usar las credenciales principales para pruebas de protocolo.
- Se conserva main. Este diagnostico no cambia el ejecutable anterior.

## Ejecutar el diagnostico

Descomprimir todo el artefacto de la prueba Windows (o descargar ambos archivos de tools en la misma carpeta).
Abrir **Abrir-diagnostico.cmd**, pulsar **Revisar Windows** y usar **Copiar informe**.
No requiere administrador, no instala programas, no solicita Apple ID ni conecta con el reloj.
Si la politica de Windows impide ejecutar el script, detenerse; no cambiar la politica ni desactivar protecciones.

El informe busca un CoreADI de Apple con firma Authenticode valida y arquitectura x64 en instalaciones habituales de iTunes/iCloud,
y consulta el servicio de dispositivo y la presencia (no los valores) de proxies. Una comprobacion de firma puede utilizar la
validacion de confianza de Windows; no hacemos peticiones de autenticacion. Las ubicaciones inaccesibles o no contempladas
son inconclusas. No se carga ninguna biblioteca ni se leen archivos de cuenta, pairing, certificados privados o tokens.

## Criterios para avanzar

1. Si existe CoreADI x64 firmado, evaluar el API y un modo de uso nativo de la identidad local; no redistribuir DLLs de Apple.
2. Si no aparece, verificar que componentes oficiales de Apple estan instalados. No instalar paquetes antiguos en esta etapa.
3. No implementar integraciones basadas en cambios de identidad o parches de memoria para superar un rechazo de Apple.
4. No copiar implementaciones de bibliotecas sin licencia aclarada.
5. Para una ruta de entrega de una app nativa comprobable, Xcode Personal Team en Mac sigue siendo oficialmente soportado,
  sin membresia anual, con perfiles de 7 dias. La disponibilidad de un Mac compatible es aun desconocida.

## Evidencia revisada

- WatchBridge report #31: https://github.com/AdminZachary/WatchBridge/issues/31
- iLoader report #1639: https://github.com/nab138/iloader/issues/1639
- AltStore Watch feature request: https://github.com/altstoreio/AltStore/issues/229
- AltStore Windows antiguo (AGPL, implementacion de autenticacion no apta para copiar a R2): https://github.com/rileytestut/AltServer-Windows/tree/41fb42bc78056f59e64566f7561ba405ef59b5d9
- Proveedor nativo experimental, manifiesto sin licencia declarada: https://github.com/nab138/apple-crates/blob/bfc6c764b3aa56948cf0f785f8d373e84d290d00/library-coreadi/Cargo.toml
- Apple Personal Team: https://developer.apple.com/help/account/basics/about-your-developer-account

No hay todavia prueba fisica de un proveedor local compatible ni de instalacion en el Apple Watch Ultra 2 del usuario.
