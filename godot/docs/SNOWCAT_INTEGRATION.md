# Snowcat — integración y verificación

> **Informe histórico:** la captura y las mediciones de abajo corresponden al GLB anterior, anteriores al GLB modificado (12.168 tris, 25 nodos, 3 materiales con textura, integrado desde `7395dfe`). La especificación vigente está en [`snowcatspec.md`](snowcatspec.md).

Worker: `task_718548d16fca` / `ctx_99ce53a9aeab`.

## Plan

- [x] Revisar vehículo, audio, garaje y callers sin descartar cambios existentes.
- [x] Añadir regresiones y comprobar el fallo por ausencia del vehículo real.
- [x] Instanciar la escena real a altura de suspensión y verificar conducción/audio.
- [x] Ejecutar import, smoke completo y comprobaciones adicionales; registrar evidencias.

## Hallazgos

- La escena y el audio procedural ya existen; se preservan y prueban.
- El garaje usaba geometría estática `SnowcatPlaceholder`; ahora instancia `Snowcat`.
- Alcance: `base_builder.gd`, `snowcat.gd`, `smoke.gd` y este informe.
- No modificar el archivo web ni los demás cambios previos del repositorio.

## Siguiente acción

Entregar este informe al coordinador; no quedan cambios de integración pendientes.

## Fase roja

`--headless --import`: exit 0.
`--headless --script res://tests/smoke.gd`: exit 1, exactamente dos fallos esperados:
`snowcat real presente en el garaje` y `el garaje no conserva el snowcat placeholder`.
Todas las pruebas aisladas de conducción, audio, pala, faros y jugador pasan.
El log muestra además dos instancias filtradas al salir, pendiente de diagnóstico.
Logs: `C:/Users/ibane/AppData/Local/Temp/opencode/snowcat-import-initial.log`
y `snowcat-smoke-red.log` en el mismo directorio.

## Diagnóstico

- Una ejecución coincidió con una edición ajena de `base_builder.gd:1053`
  (`var dir := ...` sobre Variant). El archivo ya estaba corregido a `Vector2`
  al inspeccionarlo; no se modificó esa lógica. Se detuvo únicamente ese proceso
  de Godot bloqueado y se repitió con la versión corregida.
- La siguiente ejecución no tiene fugas ni errores de script, pero detecta
  151714 triángulos: el contador incluía la geometría fallback oculta del Snowcat.
  Se conserva el límite de 600k y se cuenta solo geometría visible en el árbol,
   sin cambiar el culling ni eliminar assets.

## Cambios entregados

- `scripts/world/base_builder.gd`: precarga e instancia la escena real en
  `(10.5, 0.5, -16.8)`; elimina la geometría placeholder, sin mover los demás props.
- `scripts/vehicles/snowcat.gd`: conserva la referencia de audio existente y pasa
  `is_driving()`, `absf(throttle)`, `linear_velocity.length()` y `grounded` en física.
- `tests/smoke.gd`: comprueba vehículo único en garaje y altura apoyada, GLB real,
  fallback oculto, generador reproduciendo, seis rayos apoyados sobre un suelo real,
  entrada/salida y restauración completa del jugador/cámara, ambos faros,
  movimiento de la pala y avance por tracción con entrada mantenida durante 120 ticks.
  Comprueba también los cuatro valores reales recibidos por el audio y el apagado
  al salir. La arena física usa un mundo separado y no teletransporta el vehículo.
- El contador de presupuesto ignora nodos ocultos e incluye una regresión que
  revela el fallback para demostrar que aumenta el conteo. No se cambiaron los
  límites de presupuesto ni las pruebas del bosque: sus diferencias respecto a
  HEAD eran trabajo previo.
- La escena y `SnowcatAudio` ya estaban conectados y no se reescribieron.

## Verificación final

Binario exacto:
`C:/Users/ibane/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe`.

Desde la raíz del repositorio, se ejecutaron literalmente:

```powershell
$GODOT = "C:/Users/ibane/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
& $GODOT --headless --path godot --import
& $GODOT --headless --path godot --script res://tests/smoke.gd
```

Ambos procesos terminaron con **exit 0**. Aquel smoke tuvo **384 checks OK**,
ningún fallo, error de script ni warning; la verificación final del rediseño
dejó **477 checks OK** (ver «Rediseño del snowcat» más abajo). Salida del smoke:

```text
OK  Snowcat avanza realmente por tracción sobre suelo plano
OK  el audio recibe conductor, acelerador, velocidad y contacto reales
OK  Snowcat libera al conductor
OK  salir restaura cuerpo y procesamiento del jugador
OK  salir restaura cámara, velocidad e interacción del jugador
OK  el audio apaga el motor al salir
OK  las pruebas del Snowcat terminan sin errores de ejecución
SMOKE OK: hitos 0, 1, 2, 3, 4, 5 y 6
```

Logs completos, sin recortar, guardados en
`C:/Users/ibane/AppData/Local/Temp/opencode/`:

| Archivo | Resultado |
| --- | --- |
| `snowcat-import-final.log` | Import exacto: exit 0 |
| `snowcat-smoke-final.log` | Smoke exacto: exit 0, 384 OK; 141790 triángulos, 250 draws estimados (medición intermedia; la final es 477 OK / 152.006 tris / 235 draws) |
| `snowcat-smoke-verbose-final.log` | Repetición verbose: exit 0, sin fugas reportadas |
| `snowcat-compile.log` | 56 scripts comprobados, 0 rotos, exit 0 |
| `snowcat-audio-buses.log` | Bus Master; 0 referencias desconocidas, exit 0 |
| `snowcat-forward.log` | Forward+ real sobre GTX 1050, exit 0 |

El validador de escenas también terminó con exit 0:
`python .agents/skills/godot-nodes-scenes/scripts/check_godot_project.py godot --json`
(168 archivos, 0 errores, 0 warnings). `git diff --check` no detectó errores
de whitespace en los archivos rastreados modificados por esta tarea.

La captura `snowcat-garage-forward.png`, en el mismo directorio de evidencias,
se inspeccionó visualmente: GLB, ruedas, pala y faros presentes en el garaje.
Salida exacta de la comprobación gráfica:

```text
Vulkan 1.4.312 - Forward+ - Using Device #0: NVIDIA - NVIDIA GeForce GTX 1050
FORWARD_CHECK renderer=forward_plus position=(10.5, 0.518299, -16.8) grounded=true screenshot_error=0
```

## Límites y riesgos

- Algunas ejecuciones anteriores avisaron de dos instancias ObjectDB al cerrar;
  las dos últimas comprobaciones, verbose y exacta, terminaron sin ese warning.
  No se atribuye una causa ni se oculta su carácter intermitente.
- Se comprobó reproducción y estado del audio, no su mezcla o volumen por escucha.
- No se tocaron el archivo web ni otros cambios compartidos, ni se hizo commit.
  La revisión fue local, sin helpers ni revisor independiente.

---

## Rediseño del snowcat (2026-11-29, Tasks A–F)

Estado: **trabajo de motor e integración terminado y verde en headless; verificación
sensorial/visual pendiente**. La captura `snowcat-forward.log` / `snowcat-garage-forward.png`
citada arriba es **anterior al rediseño** y no valida el modelo actual.

### Alcance entregado

| Task | Commits | Cambio |
|---|---|---|
| A | `ad21323..23ba7c7` | GLB remodelado, 22 nodos/pivotes, 12.168 tris, `DriverEye` a 0,353 m |
| B | `..87a2975`, `..c792fbc` | Envolvente/cámaras/entrada, `near = 0,12`, LOS de foco al centro real |
| C | `..1ec5300` | Tracción única por tick, frenos, `grounded >= 3`, scroll de UV real |
| D | `..e00ef5b`, `..f2d6210` | Bus `Snowcat` a −18 dB, eventos discretos, impacto con debounce |
| E | `..2eb0787`, `..c91324c` | Pista de 6–8 m hasta GATE `(−190, −720)`, cinta 0,03 m sobre el terreno |
| F | este commit | Checks de presupuesto del vehículo y documentación final |

### Valores medidos por `tests/smoke.gd`

- GLB: 2,45 × 2,59 × 4,25 m (x,y,z), 12.168 triángulos, **6 draws**; la escena del
  vehículo suma 3 bulbos emisivos (2 faros + baliza) → 9 draws, todavía dentro del
  presupuesto global. El límite 3–6 draws se aplica al GLB, no a esos bulbos.
- `DriverEye` en `(−0,42, 1,75, −0,30)` con **0,353 m** de despeje; cámara de cabina
  `near = 0,12` anclada al ojo sin fade.
- Audio: bus `Snowcat` a −18 dB + limitador, player a −6 dB, `max_db = 0`,
  `unit_size = 5 m`, muestras ±0,6, eventos `start`/`stop`/`door`/`plow`/`brake`/`impact`.
- Escena completa: **152.006 triángulos visibles / 235 draws** (< 600k / < 1000).
- Pista: 9 puntos de la polilínea hasta GATE, 6 m de calzada con transición hasta 10 m,
  cinta de 8 m de ancho con malla visual 0,03 m sobre la colisión.

### Checklist de escucha (pendiente de oído humano con renderizador real)

- [ ] Al entrar: `start` se oye por debajo del viento; la puerta no queda tapada por `start`.
- [ ] Ralentí y aceleración: rumble 28–70 Hz y gruñido 70–180 Hz siguen al acelerador
      sin silbidos ni saturación; la reversa se distingue por fase/armónicos.
- [ ] En movimiento: orugas con grano 4–16 Hz ganan presencia con la velocidad y callan
      al frenar o sin contacto con el suelo.
- [ ] Eventos: `door`, `plow`, `brake` (silbido neumático) e `impact` se distinguen entre
      sí y del motor; un contacto sostenido no repite el golpe antes de 0,25 s.
- [ ] Al salir: `stop` se oye completo, sin que el freno sin conductor lo sobrescriba.
- [ ] Nivel: el bus `Snowcat` queda claro pero por debajo del viento, sin pumping ni
      recorte; verificar en auricular y en altavoces.

### Checklist de captura Forward+ (pendiente; no se ha ejecutado en este entorno)

No se fabricó ninguna captura: el entorno de verificación es headless y no dispone de
un flujo de captura real accesible. Repetir en una sesión Forward+ con el binario
`C:/Users/ibane/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe`:

1. **Garaje:** snowcat aparcado en `(10.5, 0.518299, -16.8)` (posición de la comprobación
   histórica). Comprobar GLB, orugas, pala, faros y baliza; sin sombras negras en la nieve.
2. **Cabina:** entrar con el jugador; la cámara debe quedar dentro de la cabina en
   `DriverEye`, sin recortar el volante ni atravesar el parabrisas (`near = 0,12`).
3. **Pista:** seguir la cinta desde la base hasta GATE `(−190, −720)`; comprobar que no
   hay z-fighting entre la malla visual y el terreno, que la nieve no muestra sombras
   negras y que el vehículo no atraviesa la calzada.
4. **Referencias del piloto** (`godot/docs/PILOT_SIGNAL_WING.md §5`, capturas 1280×720):
   `CAP_01_EXT_CANTILEVER` `pos: (−28, 3,5, −48)` mirando a `(−6, 6,5, −24)`;
   `CAP_02_INT_PANORAMIC` `pos: (−8,5, 7,6, −15,0)` mirando a `−Z`;
   `CAP_03_INT_CONSOLE_CLOSE` `pos: (−12,5, 7,5, −25,2)`;
   `CAP_04_INT_LIVING_CORNER` `pos: (−15,0, 7,5, −24,0)`.

### Verificación ejecutada (headless)

```powershell
$GODOT = "C:/Users/ibane/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
& $GODOT --headless --path godot --import
& $GODOT --headless --path godot --script res://tests/smoke.gd
```

`--import`: exit 0, sin errores. `smoke.gd`: **477 checks OK**, exit 0, `SMOKE OK: hitos 0, 1, 2, 3, 4, 5 y 6`.
El contador global de `< 600k` / `< 1000` ya existía en `smoke.gd` (checks de
`presupuesto: menos de 600k triángulos` y `presupuesto: menos de 1000 draw calls`),
por lo que no se duplicó; Task F añade solo el check de presupuesto del GLB.
