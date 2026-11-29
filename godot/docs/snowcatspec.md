# Snow Cat de Kenoma

Propuesta de dirección y especificación para el vehículo A-02. El primer recorrido que debe sentirse terminado va desde la puerta del conductor en el garaje hasta la primera parada de servicio en la pista, con una caja en la plataforma si hace falta.

## Punto de partida

El [diseño de Kenoma](DESIGN.md) pide un vehículo de servicio para llegar a platos y transformadores, transportar material y volver a la estación. El [borrador anterior](superpowers/specs/2026-11-29-snowcat-redesign-design.md) recoge los problemas observados al jugar. Su [plan de implementación](superpowers/plans/2026-11-29-snowcat-redesign.md) sirve de inventario técnico. Este documento toma como referencia el GLB actual y define qué se debe demostrar antes de dar por bueno cada cambio.

| Verificado en el workspace | Consecuencia |
|---|---|
| `node scripts/glb-stats.mjs godot/assets/models/snowcat.glb` reporta 12.168 triángulos y un envolvente de 4,250 m de largo × 2,446 m de ancho × 2,590 m de alto | El archivo ya cabe en el presupuesto. Evaluar su forma, montaje y lectura en juego antes de decidir entre retocarlo o remodelarlo. |
| El GLB contiene `DriverEye`, dos orugas, pivotes de ruedas, puertas y pala, y marcadores de faros, baliza y carga | La existencia de los nombres no certifica su posición, geometría ni conexión. Revisar cada punto en Godot. |
| `snowcat.tscn` define la cámara, la suspensión, colisiones y luces por separado | Calibrar la escena y el modelo juntos. La altura del origen del cuerpo y la del plano de contacto de las orugas cumplen funciones distintas. |
| La captura histórica de integración es anterior al GLB actual | Obtener capturas del exterior y del asiento actuales antes de comparar. |
| Hay cambios locales en el GLB, sus texturas y `Untitled.blend` | Registrar la versión local usada como referencia. Trabajar sobre una copia de la fuente de Blender en la fase de arte. |

Fuentes locales: [ficha de assets](ASSETS.md), [integración anterior](SNOWCAT_INTEGRATION.md), [escena](../scenes/vehicles/snowcat.tscn) y [script](../scripts/vehicles/snowcat.gd).

## Dirección propuesta

**Un tractor de servicio alpino de los años 80 que se siente como una extensión del garaje.** Chasis bajo con dos orugas anchas y cinco ruedas visibles por lado. Cabina corta y adelantada para dos operadores, frente chato y plataforma de carga abierta con bordes bajos. El techo sobresale sobre un parabrisas panorámico de tres paños, con un cristal central ancho y dos chaflanes acristalados. El perfil recoge la forma del mirador en voladizo de la estación. Una pala baja de curvatura sencilla, dos faros cálidos y una baliza pequeña completan la silueta. El segundo asiento reserva espacio para una futura interacción cooperativa. La primera entrega valida un puesto de conducción.

- **Forma.** Volúmenes industriales grandes, esquinas biseladas y huecos con profundidad real. En la vista lateral se distinguen cabina, caja y recorrido de la oruga. A pie se leen la manilla, el peldaño antideslizante y el asidero con una sola mirada. Integrar dos faros de trabajo rectangulares en los extremos de un travesaño bajo de acero. Detrás del asiento derecho, una caja fija de servicio con carrete de cable y tapa abatible da al vehículo un lado reconocible y deja libre el paso de carga por detrás. Concentrar detalle donde el jugador toca o mira desde cerca.
- **Materiales.** Cabina de esmalte ocre apagado, techo marfil sucio, chasis y caja en acero gris grafito, zapatas de goma oscura con mordientes metálicos, señalización ámbar puntual. Desgaste localizado en manillas, bisagras, canto de la pala y peldaños. La nieve acumulada queda en repisas y bordes fríos. Usar contraste de valores para que la silueta funcione también con los faros apagados.
- **Cabina.** Dos asientos de tela oscura, tablero bajo, dos relojes analógicos, volante robusto, palanca y mandos de calefacción. De noche la iluminación interior cae sobre el tablero y deja la pista visible. Desde el asiento se ven el horizonte, ambas esquinas bajas del parabrisas y la zona próxima frente a la pala. Mirar hacia la puerta muestra vidrio lateral y manilla dentro del rango normal de cámara.
- **Contexto.** PBR semirrealista estilizado. Exterior azul de nieve al anochecer y tungsteno cálido sobre la entrada al garaje. Usar [base-exterior.png](../../references/art-direction/base-exterior.png) para iluminación, escala y relación con el edificio.

## Comportamiento y aceptación

| Momento | Experiencia y comprobación |
|---|---|
| Acercarse | La interacción se adquiere desde el lateral a ≤3 m de la puerta, con línea de visión. Probar desde la puerta, detrás de una pared y con el asiento ocupado. |
| Subir | Una pulsación desde parado abre la puerta e interpola al ojo del conductor. Punto inicial de ajuste: 0,25 s. En cada fotograma del trayecto la vista queda libre de marco, asiento y casco. La puerta responde al mismo evento que la transición. |
| Conducir | Avance y reversa ganan velocidad progresivamente. En plano, la dirección a baja velocidad permite salir del garaje sin corregir continuamente. Soltar la entrada permite rodar, accionar el freno reduce velocidad de forma clara y mantenerlo en pendiente sostiene el vehículo. Usar 14 m/s adelante y 5 m/s atrás como techos iniciales de ajuste. |
| Leer el terreno | El chasis se mueve sobre la suspensión mientras la vista amortigua los impactos breves y conserva el horizonte legible. Validar giro lento, paso del umbral del garaje, bordes de pista, frenada en nieve y cambio avance/reversa. Medir tiempo de frenado, distancia, velocidad y contactos en plano y en pendiente para que dos ajustes se puedan comparar. |
| Estacionar y bajar | Exigir velocidad próxima a cero. Buscar suelo y espacio para toda la cápsula fuera del volumen del vehículo. Probar lado principal, lado alternativo y ambos lados bloqueados. En este último caso el jugador permanece sentado y recibe feedback. El conductor recupera control y cámara a pie. Un segundo jugador conserva los suyos durante toda la maniobra. |
| Cargar | Una caja física se coloca desde detrás a altura alcanzable, queda dentro durante una frenada normal y se puede recuperar a pie. Probar con el mismo objeto en todo el trayecto. |
| Escuchar | Ralentí diésel grave, respuesta a la carga y rodadura de oruga que crece con velocidad y contacto. Arranque, apagado, puerta y pala tienen eventos breves. Validar desde el asiento y a pie, con viento y otros sonidos activos. Registrar niveles pico y revisar que un motor sostenido permita oír las señales del entorno. |

## Contrato Blender → Godot

- Godot 4.7.2 Forward+, escala 1 m por unidad, +Y arriba y −Z delante en Godot. Objetivo del vehículo completo con pala en reposo: 4,2 × 2,4 × 2,5 m (largo × ancho × alto), con tolerancias de ±0,35 × 0,25 × 0,25 m. Comprobar además recorrido de puerta y pala, giro en el garaje y separación del portón. Registrar la transformación entre el origen del chasis y el contacto de las orugas.
- Objetivo de 8.000–14.000 triángulos y cota de asset <20.000. Apuntar a 3–6 materiales con texturas de 512 o 1024 px donde aporten lectura. Albedo en sRGB, mapas de datos en lineal. Medir los draw calls por separado: 3 materiales no implican 3 draws.
- Exportar GLB manteniendo la ruta de importación del vehículo. Entregar la fuente Blender y el GLB de revisión con sus dependencias. Conservar nombres de integración `Door_L/R`, `Track_L/R`, `Wheel_L/R_01..05`, `Plow_Blade`, `Headlight_L/R`, `Beacon`, `Cargo_Bed` y `DriverEye`. Resolver piezas visuales dentro de `SnowcatModel` para distinguirlas de áreas o luces de escena con nombres coincidentes.
- Bisagras y pala giran en sus ejes de montaje. Las ruedas deben disponer de geometría propia o de una solución de animación explícita y visible. Orugas con UV continuo y materiales de superficie independientes en ejecución para desplazarlas por lado y en reversa. Godot controla los movimientos a partir de los estados del vehículo.
- Mantener un volumen libre de 0,30 m alrededor del ojo de referencia respecto de superficies opacas. Medir distancia a la superficie de los triángulos, incluida la cara interior de paneles grandes. Validar también el frustum y el barrido de la cámara en Forward+, con look lateral y recorrido sobre baches. Las colisiones simples de Godot validan el espacio físico de salida. Una colisión del chasis no representa el interior visible de la cabina.
- La suspensión soporta el chasis en sus contactos. Repartir el esfuerzo de tracción disponible entre contactos activos y vincular su límite al apoyo y a la superficie. Validar que perder o ganar un contacto no multiplique el empuje. Calibrar casco, rayos, carga, puerta y faros con el mismo GLB y con la misma altura de reposo que usa el garaje.

## Referencias para Nano Banana

Editar primero la imagen del Snow Cat que salió del prompt original. Adjuntarla como imagen base y usar la referencia de la estación como apoyo para el perfil de la cabina. Elegir una versión del exterior y adjuntarla en las otras tres solicitudes. Para la cuarta, adjuntar también la referencia de la estación. Las cotas y pivotes se verifican sobre el modelo. Una buena imagen deja reconciliar ambos laterales, permite ubicar al conductor y muestra por dónde se accede a la carga. Guardar junto a cada imagen su prompt y el modelo que la generó.

### 1. Exterior maestro · revisión de la primera imagen

```text
Edit the attached Kenoma snowcat image. Keep the blue-hour station, grounded scale, broad twin tracks, shallow steel plow and open rear load bed. Redesign the front half as a purpose-built 1980s alpine radio-maintenance crawler. Bring the compact two-seat cab forward above the tracks. Give it a short flat nose, a broad overhanging ivory roof visor and three flat windshield panes: one wide center pane and two chamfered corner panes that echo the station's cantilevered observation room. Keep the dash and nose low enough to see the nearby snow from the seat. Set two warm rectangular work lamps at the outer ends of a dark steel crossmember. Put a small amber beacon on the roof. Show a proper step and grab handle on the driver's side. Fit a low, fixed cable-reel service cabinet behind the passenger seat, leaving the rear loading edge clear for crates. Muted ochre enamel, graphite steel, dark rubber, restrained wear at contact points. Keep roughly 4.2 m long including plow, 2.4 m wide and 2.5 m tall, with five road wheels per side. Single 16:9 front-left three-quarter image at standing eye level, with the full vehicle in frame. The roof visor, angled glass corners and wide tracked stance should read even as a small silhouette. Exclude the long pickup hood, automotive grille, futuristic light bars, logos and text.
```

### 2. Lámina para Blender

```text
Use the attached approved snowcat concept as the same vehicle. Create one clean reference sheet on a neutral light gray background, with a true orthographic front, driver's side, rear and top view in a 2 by 2 layout. Match scale across views. Keep exactly the same cab position, height, three-pane windshield, overhanging roof visor, passenger-side service cabinet, track spacing, five road wheels per side, plow curvature, roof beacon, door hinge, step, headlights and open rear cargo bed. Show the cargo bed and its rear access clearly in the top and rear views. Keep the wheels aligned to the same ground plane. Apply diffuse studio lighting and clear silhouette edges. Exclude captions, generated measurements, heavy shadows, perspective distortion and additional design variants.
```

### 3. Cabina desde el asiento

```text
Use the attached approved exterior and preserve its exact windshield shape, roofline and driver's side window. Render a single 16:9 first-person gameplay reference from the seated left driver's eye inside this same snowcat, parked toward an alpine service track at blue hour. Use ordinary game-camera perspective, with a low analog instrument panel, two round gauges, a robust steering wheel below the horizon, mechanical lever, heater controls and warm subdued dashboard lighting. Show the horizon and the snowy track through the three-pane windshield. Keep the hood and blade edge low enough to read approaching snow. The windshield pillars read at the edges, the near left window suggests room to turn the head. Matte tactile surfaces and restrained reflections. Exclude hands, HUD, digital touchscreens, fake lens blur and extreme wide-angle distortion.
```

### 4. Acceso y carga junto al garaje

```text
Place the exact approved snowcat beside the attached Kenoma garage at blue hour. Single 16:9 rear-left three-quarter gameplay reference from standing eye level. Show the driver's door open on a plausible hinge, with readable step, grab handle, seat sill and enough clear snow beside the track for a bundled adult operator to stand. Show the low open cargo bed, rear access and one plain transport crate inside the bed. Keep the original roof visor, passenger-side service cabinet, beacon, palette, track and wheel count, windshield and body proportions. Warm tungsten from the garage reveals the access points against cool snow. Keep the vehicle fully in frame. Exclude logos, text overlays, cargo cranes, extra doors and extra track assemblies.
```

## Producción y revisión en Orca

La secuencia de la fase visual es captura actual → exterior elegido → cabina y ortográficas → revisión del modelo → integración. Los modelos grandes (Google/Gemini y ChatGPT/Codex) toman las decisiones de dirección y revisan los entregables. OpenCode y los trabajadores ligeros solo ejecutan encargos acotados con el identificador exacto del modelo disponible en el catálogo local. Conviene pasar el spec, las referencias elegidas y la revisión que contiene el GLB de partida. Un worktree nuevo no recibe automáticamente cambios locales sin commit.

| Encargo | Alcance y evidencia para darlo por listo |
|---|---|
| A · Arte y montaje | Evaluar el GLB actual con las referencias elegidas. Entregar captura comparativa y explicar qué zonas requieren cambios. Si se aprueba el cambio, producir la fuente Blender y un GLB candidato con registro de dimensiones, triángulos, materiales, pivotes y despeje. |
| B · Cámara e interacción | Con la geometría que se va a probar, ajustar escena, cámara, entrada, salida y restauración del jugador. Entregar vídeo continuo desde pie hasta cabina y de vuelta, más pruebas de pared, pendiente, obstrucción y segundo jugador. |
| C · Conducción y carga | Una vez integrada la escena de B, ajustar suspensión, freno, tracción, orugas y carga dentro del flujo existente de `snowcat.gd`. Entregar datos comparables de plano y pendiente y vídeo del garaje a la pista. B y C se ejecutan en secuencia porque comparten escena, script y smoke. |
| D · Audio | Preparar y escuchar el motor y la rodadura en paralelo al arte. Integrar con C tras acordar señales de carga, marcha, contacto y eventos. Entregar una comparación de audio con el ambiente de una toma interior y una exterior. |
| Pista | Registrar las coordenadas de cualquier punto que bloquee el trayecto con el vehículo calibrado. Ajustar esos puntos como trabajo de terreno aislado y repetir el recorrido. Reservar el rediseño de cumbres para una revisión del valle. |

Antes de integrar cada cambio, ejecutar `--headless --path godot --import` y `--headless --path godot --script res://tests/smoke.gd` con el ejecutable especificado en [AGENTS.md](../AGENTS.md). Verificar exterior, cabina y recorrido en Forward+ a velocidad normal y registrar hardware y configuración. El smoke actual, la arquitectura y `godot/AGENTS.md` usan <600.000 triángulos visibles y <1.000 draws como criterios de escena. Registrar estos umbrales en la entrega si la medición los supera. El cierre del rediseño requiere una partida continua desde el garaje hasta la parada y vuelta, con acceso, conducción, frenado, carga y salida observados.
