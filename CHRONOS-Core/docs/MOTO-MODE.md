# CHRONOS Moto — alcance propuesto

Estado: candidato con tablero, rotación, estimación GPS de inclinación y meteorología opcional implementados en código; pendiente compilación y validación física. Mantener Core operativo y consolidar Fusion antes de entregar otra IPA. La ejecución CI 52161119135 fue cancelada; no hay evidencia de compilación correcta de Fusion en esa ejecución.

## Panel
Pantalla oscura, números grandes, velocidad GPS dominante, indicador de calidad, inclinación estimada (o no disponible), viento lateral/frontal meteorológico estimado (o no disponible), distancia. Rotación 0/90/180/270 persistida, layout adaptado al ancho y alto reales, bloqueo de orientación y controles durante la marcha; configurar en reposo. No confundir rotación visual con rotación física del sensor.

## Telemetría
- CoreLocation: velocidad y precisión de velocidad, distancia, rumbo verdadero y su precisión, altitud y ascenso acumulado; descartar muestras viejas/imprecisas y no rellenar huecos.
- CoreMotion: actitud y aceleración del reloj; calibración en reposo, eje de montaje definido. Si el reloj va en muñeca, la inclinación del reloj NO representa la inclinación de la motocicleta. Montaje rígido permite investigar inclinación relativa, pero las aceleraciones dinámicas y la calibración limitan la precisión. Como alternativa experimental, estimar inclinación de un modelo de giro coordinado con velocidad y cambio de rumbo GPS (atan(v * yawRate / g)); no reportar cuando precisión, velocidad, ritmo de muestras o supuestos son insuficientes. No confundir con ángulo real de la moto ni usar para recomendar maniobras. Validar únicamente de forma segura, no incentivar inclinaciones máximas.
- Viento: no hay anemómetro en el reloj. Opción meteorológica mediante conexión del reloj (Open-Meteo para uso personal no comercial, sujeto a condiciones vigentes; requiere conexión y consentimiento para transmitir ubicación aproximada). Fuente, hora de actualización y antigüedad visibles. Calcular componentes frontal/lateral mediante diferencia angular de rumbo GPS y viento desde; viento aparente = vector viento atmosférico menos velocidad terrestre. No confundir con medición local, especialmente terreno montañoso y ráfagas. Sin conectividad o datos válidos, marcar no disponible. WeatherKit requiere membresía del Apple Developer Program; no añadir entitlement por ahora.
- Recorrido: duración, distancia, medias, paradas, perfil de elevación y ruta si se implementa persistencia de puntos. Exportar GPX opcional. Diario de viajes en iPhone; no mostrar récords de conducción ni objetivos de velocidad/inclinación.
- Contexto: temperatura meteorológica (no sensor corporal), precipitación, última actualización; combustible/autonomía solamente estimada mediante datos introducidos por el usuario, sin acceso a ECU. Recordatorios de mantenimiento por kilómetros registrados, con edición de odómetro y aclaración de recorridos incompletos.

## Aceptación
- Verificar cuatro orientaciones en simulador Ultra 2, lectura a un vistazo, sin recortes; guardar preferencia y probar relanzamiento.
- Pruebas unitarias de componentes de viento (frontal, posterior, lateral, calma), rumbo 359/0, unidades, dato viejo y ausente. Comprobar cambios de orientación visual no alteran telemetría.
- Validar calibración de inclinación en banco estacionario; sin lectura válida mostrar guion y origen. Si no hay referencia independiente no afirmar precisión de inclinación de moto.
- Verificar privacidad, cache y recuperación offline; no transmitir datos sin consentimiento, ni usar ubicación precisa si no es necesaria.
- Preservar conexión WatchConnectivity y sesión local. Verificar límites de ejecución y consumo de batería; no prometer registro continuo hasta validarlo.
- Alertas hápticas discretas opcionales no garantizan seguridad. No manipular dispositivo en marcha; no usar datos meteorológicos como garantía de seguridad vial.

Referencias: https://developer.apple.com/documentation/coremotion/cmdevicemotion ; https://developer.apple.com/documentation/corelocation/cllocation/speedaccuracy ; https://open-meteo.com/en/docs ; https://developer.apple.com/weatherkit/
