# Rediseño del Snowcat — Kenoma (2026-11-29)

> **Borrador histórico:** las medidas de partida (2.336 tris, bbox 3,42 × 3,12 × 5,74 m) corresponden al GLB **pre-rediseño**. La verdad vigente está en [`../../snowcatspec.md`](../../snowcatspec.md): GLB modificado con 12.168 tris, 25 nodos, 3 materiales con textura y bbox 4,250 × 2,446 × 2,590 m, integrado desde `7395dfe`; presupuesto global `< 600k` tris.

## 1. Intención

El snowcat recién integrado no gustó en ningún aspecto al probarlo. El jugador se imaginaba una
entrada y una conducción **pulidas, bonitas, cómodas y "comfy"**, con físicas ricas; encontró un
modelo limitado por el límite de tris, un sonido fuerte y poco reconocible, una entrada física
incómoda y una cámara que se solapa con el interior. Durante esa misma prueba se notaron también
unas montañas triangulares y una pista difícil de atravesar.

**Se conserva únicamente la idea:** vehículo con orugas de tanque. Todo lo demás es mejorable.

## 2. Objetivos

1. Que subir, mirar alrededor, conducir y bajarse se sienta suave, cómodo y creíble.
2. Que el vehículo tenga una silueta y una cabina detalladas y con materialidad PBR estilizada.
3. Que el sonido se reconozca como un snowcat diésel y no moleste por volumen.
4. Que la pista se pueda recorrer de principio a fin sin atascos ni saltos raros, y que el valle
   tenga cumbres redondeadas como la referencia `base-exterior.png`.
5. Que todo lo anterior quede cubierto por regresiones y documentación al día.

## 3. No-objetivos y anti-objetivos

- No cambiar la identidad del juego ni copiar assets/audio de la inspiración.
- No convertir la entrada en un minijuego de abrir puertas ni en una simulación de caminar dentro
  de la cabina: la cápsula del jugador (1,8 m) no cabe en el casco (0,9 m).
- No meter nieve profunda ni clima como sistema completo (eso es el Hito 10).
- No subir el presupuesto global: ya es `< 600k` tris / `< 1000` draws, y la escena va en ~142k.
- No romper el co-op: el vehículo no puede robar la cámara a otros jugadores.

## 4. Restricciones

- Godot 4.7.2 stable, Forward+, GDScript tipado, `1 u = 1 m`, Y arriba, −Z delante.
- Presupuesto global `< 600k` tris visibles / `< 1000` draws / 60 FPS en GTX 1050.
- Todo el audio del proyecto es sintetizado o original; no se importan archivos de audio ajenos.
- Pipeline oficial: placeholders y lógica en Godot; diseño y decisiones de los modelos grandes (Google/Gemini y ChatGPT/Codex), ejecución acotada con OpenCode + Blender MCP.
- Verificación obligatoria: `--headless --import`, `tests/smoke.gd` en verde y captura Forward+.
- Hay trabajo sin commitear y archivos nuevos del trabajo anterior: no sobrescribir a ciegas.

## 5. Diagnóstico (hechos verificados)

| Área | Estado medido |
|---|---|
| Modelo | **Baseline histórico (GLB pre-rediseño):** `snowcat.glb` con **2.336 tris**, 22 nodos planos, 0 texturas, 12 materiales planos; bbox `3,42 × 3,12 × 5,74 m` frente a la ficha `4,2 × 2,4 × 2,5 m`. Cota documental `< 20.000`. **Estado actual** (ver `../../snowcatspec.md`): GLB modificado e integrado desde `7395dfe`, **12.168 tris**, 25 nodos, 3 materiales con textura (`SC_Body`, `SC_Track_L`, `SC_Track_R`), bbox `4,250 × 2,446 × 2,590 m`. |
| Presupuesto | Global `< 600k` tris y `< 1000` draws (commit `ad21323`). El antiguo `150k` de `godot/AGENTS.md` era la cifra obsoleta; ya está corregido a `600k`. |
| Entrada | Teletransporte directo al ojo a `(−0,45, 2,05, −0,35)`; colisión del jugador desactivada; casco `2,3×0,9×4,6` nunca se abre; puertas solo tween visual; foco por rayo que ignora cuerpos; selección por distancia ≤4 m sin línea de visión; salida a `origin.y + 0,2` sin comprobar suelo (~0,72 m por encima del garaje). |
| Cámara | `Camera3D` con `fov 74`, `near 0,05`, sin SpringArm ni suavizado: hereda el rebote de los 6 rayos 1:1. Asiento del GLB a **0,169 m** del ojo; armazón opaco envolvente hasta `y=3,15`. |
| Física | 1200 kg, 6 rayos. Fuerza motriz y lateral aplicadas **por rayo** con factor `0,5` → effectivo **×3**. `braking` solo corta el acelerador (no hay freno activo, `linear_damp=0,05`). Límite de velocidad por corrección directa de velocidad. Sin anti-roll, sin límite de adherencia, sin comprobación de pendiente. `road_factor` se evalúa solo en el centro. Orugas visuales: el scroll UV exige `material_override`, que el GLB no tiene. |
| Audio | Sintetizador `AudioStreamGenerator` 22050 Hz: motor 31–62 Hz + ruido de orugas. `volume_db=-12` pero `max_db=+3` y recorte a ±0,9 → en cabina ≈ −1,9 dB (cerca de 0 dB). Sin eventos de arranque, freno, puerta, pala ni impacto; reversa suena igual que adelante; velocidad saturada a 12 m/s aunque el máximo es 14. |
| Terreno | Ruido RIDGED con exponentes 1,45 / 1,35 / 1,35 que afilan cúspides. Anillos de 32 y 48 m submuestrean ruidos de 9–48 m (por debajo de Nyquist) → dientes de sierra. Normales de sombreado con `eps=1,4 m` sobre facetas de hasta 48 m. |
| Pista | Campo escalar de **4 m** de ancho que conserva un **15 % del relieve**; salto sin suavizar en `d≈46 m`; máscara de vértice intermitente en anillos gruesos; lista de postes recortada a 6 puntos mientras la pista llega a `(−190,−720)`. |
| Pruebas | `smoke.gd` prueba el snowcat solo sobre una caja plana de 80×80: no hay prueba en pendientes, terreno real, cámara ni eventos de audio. |

## 6. Decisiones de diseño

### 6.1 Modelo y materiales (Bloque A)

- Remodelar en Blender con Blender MCP, exportando a `godot/assets/models/snowcat.glb` (mismo
  nombre, se conserva el UID de importación). Objetivo **8.000–14.000 tris**, por debajo de la cota
  existente de 20.000: **no hace falta cambiar ningún límite**.
- Dimensiones reales de la ficha A-02: ~`4,2 × 2,4 × 2,5 m`; corregir la ficha con el bbox final.
- Jerarquía con pivotes reales (la actual es plana): `Track_L/R`, `Wheel_*`, `Door_L/R`,
  `Plow_Blade`, `Cargo_Bed`, `Beacon`, `Headlight_L/R`.
- Superficies con biselado y detalle (panelado, remaches, rejillas, guardabarros, enganches,
  $-escaleras de acceso), no prismas desnudos. PBR estilizado con texturas albedo/roughness/metallic
  generadas en Blender (512–1024 px), sin logos y sin fotorrealismo sucio.
- Cabina **habitable y despejada**: asiento, tablero, volante, palancas, calefactor y una ventana
  lateral real. Se define un nodo `DriverEye` (`Marker3D`) con **≥ 0,30 m de despeje** a cualquier
  malla opaca; la cámara de Godot se ancla ahí. La ficha A-02 pasa a incluir esta cota.
- Orugas con UV continuo y material exportado de forma que `snowcat.gd` pueda desplazar el scroll
  sin depender de `material_override` del fallback.
- El GLB es visual; el envolvente físico se **recalibra** a las dimensiones nuevas: casco, los 6
  rayos de suspensión, `Cargo_Bed` y `CabInteractable` se reubican en `snowcat.tscn` y se ajustan sus
  checks. No se conservan las posiciones del modelo viejo de 3,42 × 3,12 × 5,74 m.

### 6.2 Cabina y cámara (Bloque B)

- `CabCameraRig` se ancla al nodo `DriverEye` del GLB (si falta, usa un `Marker3D` de la escena con
  el mismo valor). `near = 0,12`, `fov = 74`.
- El brazo es **solo un clamp de seguridad** anclado en el ojo: una sonda esférica de radio `0,18`
  comprueba despeje, pero la cámara nunca se saca fuera de la cabina. No hay jerarquía de
  "salida" ni capas de colisión nuevas.
- Filtro exponencial (~12/s) sobre el movimiento vertical y la rotación del cuerpo para que el
  rebote de la suspensión no se transmita 1:1. Mirada limitada a `±0,6` rad en yaw y `±0,36` en
  pitch, también interpolada.
- Transición de 0,25 s al entrar y salir (posición y rotación de cámara con easing), sin salto.

### 6.3 Entrada y salida (Bloque B)

- El foco del jugador pasa a considerar también cuerpos para la comprobación de línea de visión;
  el `CabInteractable` sigue en layer 2 pero se valida que no haya sólido entre jugador y puerta.
- `enter()`: exigir que el jugador esté a pie, a ≤3 m de la **puerta** (no del centro del área) y
  con línea de visión. Sincronizar el tween de puertas (0,22 s) con la transición de cámara.
- `exit()`: raycast hacia abajo desde el punto de salida; colocar los pies en `hit_y + 0,05`, con
  un margen de despeje de la cápsula. Si no hay suelo válido, buscar el punto alternativo del otro
  lado o cancelar la salida con feedback.
- No se añade netcode en este rediseño: no hay infraestructura multiplayer en el proyecto. Se
  establece una convención de *jugador local* (dueño del asiento) para que la cámara solo se active
  para él, sin forzar `camera.current` global, y una regresión con varios nodos `Player` que
  compruebe que no se roba la cámara ajena.

### 6.4 Física y sensación (Bloque C)

- Calcular tracción y adherencia **una vez por tick**, con la normal media de los contactos, y
  aplicarlas en el centro de masa: se elimina el ×3 de los 6 rayos y se proyecta sobre la pendiente.
- Límites de adherencia: `|F_lateral + F_tracción| ≤ μ · Σ N`, con `μ = lerp(0,55, 1,0, road_factor)`.
- Frenos reales con conductor: fuerza longitudinal opuesta a la velocidad y par angular, con
  intensidad proporcional a la velocidad; `linear_damp` vuelve a ser bajo solo al acelerar.
- Límite de velocidad por fuerzas que se desvanecen al acercarse a 14 m/s (5 en reversa), dejando
  el recorte directo solo como red de seguridad.
- Suspensión: anti-roll por eje, tope de rebote y `grounded` con umbral de contactos. Dividir la
  evaluación de `road_factor` por lado (oruga izquierda/derecha) para que una oruga en nieve y otra
  en pista no tengan la misma tracción.
- Animación de orugas: mover el UV del material real del GLB (no el `material_override`) según
  `speed / WHEEL_RADIUS`.

### 6.5 Audio (Bloque D)

- Bus dedicado `Snowcat` con ganancia ≈ −18 dB y un limitador suave; enrutar el `AudioStreamPlayer3D`
  a ese bus. `max_db = 0`, recorte de muestras a ±0,6 y `unit_size` revisado para que en cabina
  quede claramente por debajo del viento.
- Motor diésel por capas: rumble subgrave (28–70 Hz), gruñido medio (70–180 Hz) con ruido filtrado,
  y ticks mecánicos. RPM con inercia (~0,4 s) derivada de velocidad + acelerador + pendiente; carga
  audible al acelerar y al frenar. Marcha atrás con carácter distinto (usa el signo del throttle).
- Orugas: ruido filtrado 300–3000 Hz con grano 4–16 Hz, ganancia por velocidad y `grounded`.
- Eventos discretos: arranque (0,6 s), apagado, puerta, pala hidráulica, frenada (silbido neumático)
  e impacto (golpe escalado por el impulso). `snowcat.gd` pasa también `braking`, el signo del
  acelerador y el impulso de colisión.
- Mezcla comprobada por escucha en Forward+, no solo por estado del generador.

### 6.6 Terreno, montañas y pista (Bloque E)

- Bajar exponentes que afilan cúspides: ridge `1,45 → 1,18`, gully `1,35 → 1,12`, cordón
  `1,35 → 1,12`, conos de pico `1,55/1,5 → 1,3`. Mantener la altura general del valle.
- Atenuar las octavas con longitud de onda < 4× el paso de malla en los anillos Mid/Outer/Far
  mediante una función `height_lo()` interna, sin cambiar la firma de `height_at(x, z)`: los callers
  externos (`snowcat.gd`, `base_builder.gd`, `smoke.gd`) siguen usando la altura canónica completa.
  En las zonas de solape entre anillos se interpola suavemente (`smoothstep`) de `height_lo` a
  `height_at` para que no haya saltos en las costuras; la colisión de cada anillo se genera con los
  mismos vértices que su silueta. Normales de sombreado con `eps` igual al paso de cada anillo
  (4/12/32/48 m).
- Pista: ensanchar a **6–8 m**, eliminar el 15 % de relieve restante (peso 1,0), suavizar con
  `smoothstep` el salto en `d≈46 m`, y extender la lista de postes/mojones a todo el trazado hasta
  `GATE (−190,−720)`.
- Añadir una cinta de pista muestreada cada 2 m sobre `height_at` (nieve compactada) para que la
  traza sea continua en los anillos gruesos. **Sí se exige poder conducir hasta `GATE`**: la cinta
  lleva una colisión ligera propia además de la del terreno, porque los triángulos de 48 m del
  anillo Far no bastan para una pista transitable.
- Reubicar farolas, mojones y barreras fuera de la calzada ensanchada (6–8 m), ajustando también
  sus cajas de colisión en `base_builder.gd`.
- Verificar contra `references/art-direction/base-exterior.png`: cumbres redondeadas, pista ancha
  que gira suavemente, sin sierra de dientes.

### 6.7 Pruebas y documentación (Bloque F)

- `tests/smoke.gd`: añadir regresiones de despeje de cámara, conducción en pendiente real, salida
  apoyada, eventos de audio, continuidad de la pista y presupuesto. Mantener los checks existentes.
- `docs/ASSETS.md`: actualizar §5 (tris reales, estado integrado), §6 (A-02 con `DriverEye`, bbox
  y materiales) y §7 (audio).
- `godot/AGENTS.md`: ya corregido `150k → 600k` (cifra vigente), en concordancia con el resto de docs.
- `docs/TASKS.md`: marcar el Hito 8 cuando pase la verificación completa.

## 7. Orden de ejecución

1. **A** — Modelo en Blender + fichas (`ASSETS.md`). Define pivotes y `DriverEye`.
2. **B** — Cabina, cámara, entrada/salida.
3. **C** — Física y animación de orugas.
4. **D** — Audio y bus.
5. **E** — Terreno, montañas y pista (independiente de A–D; puede adelantarse).
6. **F** — Pruebas, capturas Forward+ y documentación.

A es prerrequisito de B para las cotas definitivas; C y D pueden empezar contra el GLB actual.
Cada bloque se verifica por separado antes de seguir.

## 8. Lo que queda al builder

- Los valores exactos de curvas de RPM, constantes de frenado y `μ` se ajustarán con pruebas de
  conducción; las cifras de esta especificación son el punto de partida.
- La posición final de `DriverEye` se decide con una captura desde dentro: debe quedar despejada.
- La paleta y el detalle del remodelo se atienen a la biblia visual de `ASSETS.md` §1–§3.
- Si Blender MCP deja de responder, se exporta el GLB con el pipeline local del repo y se documenta.

## 9. Verificación final

```powershell
$GODOT = "C:/Users/ibane/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
& $GODOT --headless --path godot --import
& $GODOT --headless --path godot --script res://tests/smoke.gd
```

Además: captura Forward+ del garaje, de la cabina desde dentro, de la pista y del valle; conteo de
tris del GLB con `scripts/glb-stats.mjs`; y escucha del audio en el bus `Snowcat`.
