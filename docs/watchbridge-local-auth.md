# WatchBridge: investigacion de autenticacion local (2026-12-26)

## Estado y alcance

- WatchBridge R2: build verificado, pruebas offline 186/186; prueba real del usuario: GrandSlam -29004 antes de 2FA.
- El error ocurre tambien en otros clientes; no sabemos si una biblioteca nativa evitara el problema de compatibilidad.
- No se repetiran intentos de login ni se cambiaran identidades de dispositivo. No usar las credenciales principales para pruebas de protocolo.
- Se conserva main. Este diagnostico no cambia el ejecutable anterior.

## Ejecutar el diagnostico

Usar WatchBridge Diagnostics 1.0.0, artefacto Windows verificado:
https://github.com/AXIOMZERO-lab/reloj/actions/runs/51920813665/artifacts/17901665682

Abrir el EXE portable o el instalador con desinstalador, pulsar Revisar Windows y Copiar informe.
No requiere administrador; el usuario no necesita comandos. No carga DLLs, no realiza
autenticacion ni lee almacenes de credenciales. La firma se valida con confianza en cache,
sin comprobar revocacion en linea.

## Resultado de prueba fisica (2026-12-26)

- La aplicacion oficial Apple Devices reconoce el iPhone por USB (confirmacion manual).
- Se detectaron CoreADI64.dll y CoreADI.dll x64, version 7.2.0.0, con firma Apple
  confiable en cache. No se ejecutaron sus funciones.
- La consulta del servicio clasico de dispositivos fue inconclusa. La deteccion oficial
  del iPhone demuestra conectividad USB en ese entorno, no compatibilidad con el transporte de Bridge.
- El bloqueo previamente reproducido sigue siendo GrandSlam -29004 en la autenticacion inicial,
  antes de la fase de firma y despliegue. No se atribuye a la conexion USB.
- WatchBridge upstream solo declara el proveedor remote_v3 en el modulo anisette. El
  candidato library-coreadi usa una interfaz privada y no tiene licencia explicita en su
  manifiesto revisado; su presencia no prueba compatibilidad ni autoriza su incorporacion.
- Informes recientes de iLoader reproducen el mismo error incluso en equipos que tienen
  Apple Devices/iTunes y en otros sistemas. Ver #1600, #1602 y #1624:
  https://github.com/nab138/iloader/issues/1600
  https://github.com/nab138/iloader/issues/1602
  https://github.com/nab138/iloader/issues/1624

Decision: conservar la compilacion R2 y no solicitar mas intentos de autenticacion
ni desinstalar los componentes oficiales. Un proveedor local requiere una implementacion
con licencia clara, interfaz compatible y prueba real independiente. No hay instalador R3
funcional ni solucion verificada del rechazo de Apple.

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

## R3: verificacion estatica del candidato

WatchBridge Diagnostics 1.1.0 verifica la existencia de una exportacion candidata en
la tabla PE de CoreADI x64 firmado. Diferencia exportacion directa, reenviada, ausente
e inspeccion inconclusa. No ejecuta la DLL, no llama a sus funciones ni recoge tokens.
La presencia de una exportacion no valida su ABI, licencia, dependencias ni autenticacion.
El instalador mantiene el mismo AppId que la version 1.0.0. La actualizacion sobre una
instalacion real previa no se ha probado; la instalacion limpia y desinstalacion si.

CI Windows verificada: https://github.com/AXIOMZERO-lab/reloj/actions/runs/51923448040
Artefacto: https://github.com/AXIOMZERO-lab/reloj/actions/runs/51923448040/artifacts/17902626706
SHA256 del ZIP: 6a4f911bb7258157399a5de9f8c9a14ed867bcc0671a45fb3bc477b3affa2094

La comprobacion del equipo real sigue pendiente. R3 aun no autentica ni instala IPA.
