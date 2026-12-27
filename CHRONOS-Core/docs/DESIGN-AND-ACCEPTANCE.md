# CHRONOS Fusion — contrato de diseño y entrega

Estado: revisión de ingeniería, no versión publicada. Base auditada: 483fdd0c242f6985a19bdc530aebd9d8bb8fcf44. Core 1.0 es el último respaldo comprobado físicamente (Pong). No cambiar main ni chronos-core; conservar identificadores y cadena de instalación. La compilación de Fusion aún debe pasar CI y prueba física.

## Producto
CHRONOS es un instrumento personal de movilidad y exploración, no un menú de demostraciones. El reloj mide, registra y presenta información útil de manera autónoma cuando el sistema lo permite; el teléfono organiza el historial. Prioridad: calidad de medición, legibilidad de un vistazo, conservación de datos y autonomía. Evitar funcionalidades de adorno y botones para consultar datos que se pueden actualizar automáticamente.

## Lenguaje visual
- Negro OLED #000000 y superficies discretas #141C24; texto #F5F7FA; ámbar #FAAD3D (movilidad), turquesa #63DEC7 (orientación y señal válida), rojo reservado a error o acción destructiva. No depender exclusivamente de color.
- Números tabulares; velocidad dominante, unidad explícita; etiquetas legibles y nunca recortadas; ausencia de lectura como raya y estado explicado, nunca cero artificial.
- Inicio: velocidad actual, calidad GPS, distancia/tiempo y estado de sesión con acción principal visible sin scroll en Ultra 2. Un gesto horizontal abre Exploración; otro abre Bitácora. La zona de diagnóstico (incluye Ping original) vive en ajustes/bitácora, no compite con instrumentos.
- Exploración: brújula, rumbo/referencia, altura y fuente, presión, punto guardado y distancia/dirección en línea recta. No confundir norte magnético con verdadero ni rumbo GPS con orientación del reloj; no simular navegación vial.
- Bitácora: estado (grabando/pausa/guardado), último recorrido, transferencia, historial y detalle en iPhone. Confirmar reemplazo/borrado de datos. No pedir confirmación para cada lectura.
- Haptics breves solo para inicio, final, guardado y avisos relevantes. Sin animaciones gratuitas; contrastes, VoiceOver y tamaños dinámicos probados. Diseñar icono original coherente en ambos targets. No copiar esferas ni pantallas propietarias.

## Datos y comportamiento
1. GPS: distinguir permiso denegado, aproximado, búsqueda, señal buena/débil y obsoleta; calidad derivada de precisión y antigüedad, no de mera existencia. Mostrar velocidad solo con calidad suficiente; usar precisión de velocidad si disponible. No contar saltos ni deriva en reposo; reiniciar ancla tras lagunas o permisos revocados. Validar coordenadas, finitud y timestamps.
2. Grabación: máquina de estados explícita; tiempo activo diferente de tiempo total; almacenamiento local recuperable y escritura atómica, incluyendo sesión en progreso; restaurar tras interrupción sin inventar trayectos. Mantener métricas al perder enlace con iPhone. No afirmar registro de pantalla apagada hasta comprobar modo de ejecución realmente autorizado; mostrar pausa y huecos durante suspensión.
3. Altitud: separar barométrica/absoluta/GPS y marcar dato obsoleto; presión real en hPa, no presión meteorológica corregida al nivel del mar. Si sensor no disponible, informar sin fabricar.
4. Rumbo: indicar tipo y calidad; distancia y bearing de punto guardado son geodésicos, no instrucciones de carretera. Confirmar sobrescritura del punto y conservar coordenadas localmente.
5. Sync: UUID estable, deduplicación, envío idempotente, reintento automático al reactivarse sesión; distinguir en cola, entregado y recibido/persistido; no perder historial por cortes de conexión. El usuario no debe pulsar sincronizar como paso normal. Definir retención explícita y exportación antes de destruir registros antiguos.
6. Privacidad: no enviar GPS a servicios externos; sin credenciales en repositorio. Conservación local, control del usuario y permisos mínimos.

## Alcance de la siguiente entrega coherente
Tablero + orientación + punto de referencia + bitácora fiable + apariencia consistente en ambos dispositivos. Poner a punto las capacidades ya implementadas antes de incorporar mapas de ruta, GPX, voz, HealthKit o audio. Estas últimas se integrarán solo con permisos y comportamiento verificados, sin botones ficticios. Comprobar posibilidad de ejecución de ubicación en segundo plano con perfiles actuales de cuenta gratuita y API oficial antes de prometer grabación continua. No introducir HealthKit o App Groups en la compilación estable como apuesta.

## Puertas de calidad
A. CI: XcodeGen y xcodebuild para dispositivo real; revisar avisos relevantes; estructura IPA, binarios, Info.plist, IDs originales y companion embebido; SHA del artefacto y commit anotados; nunca publicar si falla.
B. Pruebas reproducibles automatizadas: cálculo de distancia y velocidad, rechazo de muestras viejas/malas, pausa/reanudación, elevación ausente, bearing 0/360, persistencia/recuperación y deduplicación; sin sensores reales en CI, usar datos sintéticos de prueba claramente separados del runtime. Registrar ejecución y resultados. 
C. Diseño: simulador Ultra 2 y pantalla iPhone pequeña; ausencia de solape y recorte, tablero visible sin scroll habitual, configuración accesible y métricas actualizadas sin saltos de layout. Verificar VoiceOver, contraste, texto largo y tamaños.
D. Instalación: WatchBridge con mismo Apple ID/perfiles compatibles; confirmar que ambas apps arrancan y Pong; no retirar Core funcional salvo necesidad demostrada. No revocar certificados sin consentimiento.
E. Prueba física segura a pie: GPS al aire libre, reposo sin deriva sustancial, trayecto de distancia conocida, guardar punto y aproximarse a él; altitud/presión razonables pero no tratarlas como medición certificada. Comparar con aplicación nativa como referencia aproximada. Interrumpir permiso, bloquear/bajar muñeca, cerrar app, desconectar iPhone, reabrir y sincronizar; documentar pérdidas y límites. Probar batería/temperatura durante sesión, sin fijar promesas antes de medir. Nada de manipular reloj conduciendo.
F. Entrega: una única IPA candidata por ciclo de aceptación, más instrucciones, estado de pruebas y límites reales. Las iteraciones internas de código no son versiones para el usuario. Si falta una puerta, conservar estado candidato.

## Hallazgos concretos del código Fusion auditado
- Indicador actual colorea de turquesa cualquier precisión no nula, aunque sea pobre; separar calidad y autorización.
- Registros terminados se guardan en UserDefaults, pero la sesión activa existe en memoria: posible pérdida al terminar el proceso. No declarar recuperación implementada.
- Sincronización manual encola el conjunto completo; no hay confirmación de persistencia del receptor ni reintento automático tras activación, y existe límite silencioso de 100.
- El registro se pausa al pasar escena a inactiva y no expone de forma suficientemente prominente la pausa. No equivale a seguimiento con pantalla apagada.
- Vistas usan ScrollView con acción principal después del velocímetro y varias métricas; validar y reducir scroll con dimensiones reales.
- GPS muestra velocidad aun con baja precisión horizontal; mecanismo de ancla/rechazo y cálculo de promedio necesitan pruebas, especialmente reposo y pérdida de calidad.
- No hay pruebas de UI física, batería, ni sensores de Fusion confirmadas; CI todavía no ha producido evidencia.
- La configuración auditada no incluye catálogo de icono explícito; completar identidad gráfica antes de cierre.

El presente documento no modifica el comportamiento de la app ni inicia otra compilación. Se usa como criterio para consolidar el código tras el resultado de CI.
