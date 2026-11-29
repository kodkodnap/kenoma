# Rediseño del Snowcat Implementation Plan

> **Plan histórico:** redactado contra el GLB pre-rediseño (2.336 tris, bbox 3,42 × 3,12 × 5,74 m). El estado vigente está en [`../../snowcatspec.md`](../../snowcatspec.md): GLB integrado desde `7395dfe`, 12.168 tris, 4,250 × 2,446 × 2,590 m, 25 nodos y 3 materiales con textura; presupuesto global `< 600k` tris.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rediseñar por completo el snowcat de Kenoma —modelo, cabina/cámara, físicas, audio y pista— para que subir, conducir y bajarse se sienta pulido, cómodo y creíble.

**Architecture:** Seis bloques independientes encadenados por interfaces: A reemplaza el GLB y fija el envolvente; B ancla la cámara al ojo del conductor y valida entrada/salida; C reescribe la integración de fuerzas para que la tracción se aplique una vez; D rehace el sintetizador con bus propio y eventos; E suaviza el terreno y construye una cinta de pista con colisión; F cierra regresiones y documentación. Cada bloque deja el proyecto compilable y `smoke.gd` en verde.

**Tech Stack:** Godot 4.7.2 stable, Forward+, GDScript tipado, Blender MCP + glTF 2.0 (GLB), GDScript `AudioStreamGenerator`, `PhysicsRayQueryParameters3D`, `ConcavePolygonShape3D`.

**Spec:** `godot/docs/superpowers/specs/2026-11-29-snowcat-redesign-design.md`

## Global Constraints

- Godot 4.7.2 stable, Forward+, GDScript tipado, `1 u = 1 m`, Y arriba, −Z delante.
- Presupuesto global `< 600k` tris visibles / `< 1000` draws / 60 FPS en GTX 1050.
- Snowcat: 8.000–14.000 tris; 3–6 draws; sin subir la cota de 20.000 tris de `ASSETS.md` §2.
- Todo el audio del proyecto es sintetizado u original; no se importan archivos de audio ajenos.
- `DriverEye` con **≥ 0,30 m** de despeje a cualquier malla opaca; `near = 0,12`; brazo de cámara = clamp de seguridad de radio `0,18`, sin sacar la cámara de la cabina.
- Bus de audio `Snowcat` a **−18 dB**; `max_db = 0`; recorte de muestras a ±0,6.
- Pista de **6–8 m**, peso de relieve 1,0, sin salto en `d≈46 m`, transitable hasta `GATE (−190,−720)`.
- Verificación obligatoria: `"C:/Users/ibane/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe" --headless --path godot --import` y el mismo con `--script res://tests/smoke.gd`; además captura Forward+ real.
- Hay trabajo sin commitear y archivos nuevos del trabajo anterior: **nunca** usar `git add .`; añadir solo los archivos de cada tarea y, si un archivo ya tenía cambios del usuario, usar `git add -p` para incluir solo los hunks de esta tarea.

## Review Focus

- **Ojo dentro del asiento/armazón:** al entrar, la cámara debe quedar a ≥0,30 m de toda malla opaca y con `near ≥ 0,12`; se comprueba en la Task B con `_min_eye_clearance()` sobre los vértices del GLB.
- **Salida flotando o enterrada:** después de `exit()`, los pies deben quedar a 0,05 m del suelo raycast, no a `origin.y + 0,2`; se comprueba en la Task B con un suelo inclinado en la arena.
- **Tracción ×3 y recorte directo de velocidad:** con 6 rayos, la fuerza motriz se aplica una sola vez por tick y la velocidad no se recorta por debajo del límite; se comprueba en la Task C con `debug_traction_calls == 1` y un test en pendiente.
- **Audio que ensordece en cabina:** el bus `Snowcat` debe estar a −18 dB, `max_db = 0` y las muestras limitadas a ±0,6; se comprueba en la Task D leyendo `AudioServer` y el estado del sintetizador.
- **Pista intransitable / props en el carril:** la cinta de colisión debe existir y llegar a GATE, y los props con caja deben tener `road_factor < 0,1`; se comprueba en la Task E muestreando la polilínea y las posiciones de farolas y mojones.

---

### Task A: Modelo y envolvente

**Files:**
- Modify: `godot/assets/models/snowcat.glb` (se regenera, mismo nombre y UID de importación)
- Modify: `godot/tests/smoke.gd` (helper `_check_model_shape` dentro de `_test_snowcat`)
- Modify: `godot/docs/ASSETS.md` (§5 fila A-02 y §6 ficha A-02)
- Test: `godot/tests/smoke.gd`

**Interfaces:**
- Consumes: `Snowcat.model_root`, `Snowcat.fallback`, `Vehicle` de `_test_snowcat` (ya existentes).
- Produces: nodos `DriverEye`, `Track_L/R`, `Wheel_L_01..05`, `Wheel_R_01..05`, `Door_L/R`, `Plow_Blade`, `Cargo_Bed`, `Beacon`, `Headlight_L/R`; bbox local `2,4 × 2,5 × 4,2 m` (x,y,z) con tolerancia ±0,25/0,25/0,35; 8.000–14.000 tris. La Task B consume `DriverEye` y estos nombres; la Task C consume `Track_L/R` y su material real.

- [ ] **Step 1: Escribir el test que falla**

Añadir en `godot/tests/smoke.gd`,justo antes de `_test_snowcat`, un helper `_check_model_shape(vehicle: Snowcat, failures: Array[String]) -> void` que:
  - Declarar `func _min_eye_clearance(vehicle: Snowcat) -> float` en `smoke.gd`, que devuelve la distancia mínima desde `DriverEye.global_position` a los vértices transformados de los `MeshInstance3D` del GLB cuyo material no contenga `Glass` (si no hay vértices, devuelve `INF`).
  - Obtenga `var model := vehicle.model_root.get_child(0) as Node3D` y falle si es null.
  - Una todos los `MeshInstance3D` descendientes en una `AABB` expresada en el espacio local de `vehicle` (usar `vehicle.global_transform.affine_inverse() * mesh.global_transform * mesh.mesh.get_aabb()`).
  - Compruebe `absf(size.x - 2.4) < 0.25`, `absf(size.y - 2.5) < 0.25`, `absf(size.z - 4.2) < 0.35`, con mensajes separados por eje.
  - Sume `mesh.get_faces().size() / 3` para todos los meshes y compruebe `8000 <= tris <= 14000`.
  - Compruebe `model.find_child("DriverEye", true, false) != null`.
Llamarlo desde `_test_snowcat` justo después de la comprobación de carga del GLB.

- [ ] **Step 2: Verificar que falla**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected (historial): FAIL en `_check_model_shape` frente al baseline del GLB pre-rediseño (bbox 3,42 × 3,12 × 5,74 m y 2.336 tris). El GLB actual ya tiene 12.168 tris y bbox 4,250 × 2,446 × 2,590 m, dentro del rango objetivo de 8.000–14.000 tris; este paso quedó obsoleto.

- [ ] **Step 3: Remodelar el GLB con Blender MCP**

Con `tools.blender` (usar `execute_blender_code`; `get_addon_status` puede fallar por handshake, `get_scene_info` funciona):
  - `bpy.ops.wm.read_factory_settings(use_empty=True)` para no heredar los 48 meshes de la escena actual.
  - Construir el snowcat con jerarquía real de pivotes y los nodos de la sección Interfaces. Chasis y cabina con bisel (`bevel` modifier aplicado), panelado y rejillas; orugas con UV continuo y material propio (no `material_override`); interiores con asiento, tablero, volante, palancas y calefactor; ventana lateral real.
  - `DriverEye` como `Empty` en `(-0,42, 1,75, -0,30)` local, con ≥0,30 m de despeje a toda malla opaca; excluir solo el material de cristal. Ya presente en el GLB actual; verificar posición exacta y despeje.
  - Materiales `SC_*` PBR estilizado con texturas albedo/roughness/metallic generadas en Blender (512–1024 px), sin logos. Leer los identificadores de enum antes de asignarlos; no hardcodear enumeraciones.
  - Animaciones `door_open_L`, `door_open_R`, `plow_lift` (un canal cada una) sobre los pivotes reales. Ya presentes en el GLB actual; verificar canales y pivotes.
  - Exportar con `bpy.ops.export_scene.gltf(filepath="C:/Users/ibane/Documents/proyecto_personal/kenoma/godot/assets/models/snowcat.glb", export_format="GLB", export_animations=True)` y verificar con `look` que la silueta y la cabina son habitables.
  - Si el despeje de `DriverEye` no se puede lograr con la geometría final, mover el `Empty`, no relajar la cota.

- [ ] **Step 4: Reimportar y verificar el test**

Run: `$GODOT --headless --path godot --import` y después `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: ambas sin errores; `_check_model_shape` en verde.

- [ ] **Step 5: Actualizar ASSETS.md**

En `godot/docs/ASSETS.md` §5, fila A-02: tris reales medidos, estado `integrado`, draws. En §6, ficha A-02: bbox final, `DriverEye`, materiales y animaciones.

- [ ] **Step 6: Commit**

```bash
git add godot/assets/models/snowcat.glb godot/tests/smoke.gd godot/docs/ASSETS.md
git commit -m "feat: remodel snowcat with habitable cab and real pivots"
```

---

### Task B: Cabina, cámara, entrada y salida

**Files:**
- Modify: `godot/scenes/vehicles/snowcat.tscn` (`BodyCollision`, `Suspension`, `Cargo_Bed`, `CabInteractable`, `CabCameraRig/Camera3D`)
- Modify: `godot/scripts/vehicles/snowcat.gd:95-131`, `:171-190`, `:480-494`
- Modify: `godot/scripts/player/player.gd:218-240`
- Modify: `godot/tests/smoke.gd` (`_test_snowcat`)
- Test: `godot/tests/smoke.gd`

**Interfaces:**
- Consumes: `DriverEye` y nombres de mallas de la Task A; `Snowcat.enter(player)`, `Snowcat.exit()`, `cab_camera_rig`, `cab_interactable`.
- Produces: `Player.has_line_of_sight_to(point: Vector3) -> bool` (ray desde `camera.global_position` a `point`, mask `1`, `collide_with_bodies=true`, `collide_with_areas=false`, verdadero si no hay impacto antes de `distancia - 0,15`); `Snowcat._can_enter(player: Player) -> bool` (≤3,0 m al Marker3D `DoorPoint` y LOS); `Snowcat._find_ground(point: Vector3) -> Vector3` (ray abajo mask 1, devuelve `hit.position.y + 0,05` o `Vector3.INF` si falla); `Snowcat.debug_eye_clearance: float`.

- [ ] **Step 1: Escribir los tests que fallan**

En `_test_snowcat`, después de `vehicle.enter(operator)`, añadir comprobaciones de:
  - `vehicle.cab_camera.near >= 0.12`;
  - `vehicle.debug_eye_clearance >= 0.30` (calculado con `_min_eye_clearance(vehicle)`: distancia mínima entre `DriverEye.global_position` y los vértices transformados de los `MeshInstance3D` del GLB cuyo material no contenga `Glass`);
  - `cab_camera_rig.global_position.distance_to(driver_eye.global_position) < 0.02` justo tras entrar.
Después de `vehicle.exit()`, comprobar `absf(operator.global_position.y - 0.05) < 0.06` sobre el suelo plano de la arena (y=0).
Añadir un segundo operador `operator2`, llamar `vehicle.enter(operator2)` mientras `operator1` es el conductor y comprobar `vehicle.get_driver() != operator2` y que `operator2.camera.current == false`.
Añadir un test de bloqueo: colocar una caja estática entre el operador y `DoorPoint`, llamar `_can_enter(operator)` y comprobar `false`.

- [ ] **Step 2: Verificar que fallan**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: FAIL en `near`, despeje y altura de salida.

- [ ] **Step 3: Alinear el envolvente en `snowcat.tscn`**

Ajustar los subrecursos y nodos a la nueva caja `2,4 × 2,5 × 4,2`:
  - `BoxShape_hull = Vector3(2.2, 0.8, 4.0)`, `BodyCollision.position = (0, 0.75, 0)`;
  - 6 rayos en `x = ±0,95`, `z = -1,5 / 0 / +1,5`, `y = 0,55`, `target_position = (0, -1,35, 0)`;
  - `BoxShape_cargo = Vector3(1.5, 0.6, 1.4)`, `Cargo_Bed.position = (0, 1,2, 1,1)`;
  - `BoxShape_cab = Vector3(2.0, 1.8, 1.8)`, `CabInteractable.position = (-1,25, 1,3, -0,6)`;
  - añadir `Marker3D` hijo `DoorPoint` en `(-1,2, 1,55, -0,35)`;
  - `CabCameraRig.position` pasa a ser controlada por código desde `DriverEye`; `Camera3D.near = 0,12`.

- [ ] **Step 4: Implementar la lógica de cabina**

En `player.gd`, añadir `has_line_of_sight_to(point: Vector3) -> bool` con la firma y el rayo de Interfaces; en `_update_focus`, si el objetivo es `Interactable` y no hay LOS a `target.global_position`, dejar `target = null`.
En `snowcat.gd`:
  - `_ready()`: caches `_driver_eye := _part("DriverEye")`, `_door_point := get_node_or_null("DoorPoint")`, `_eye_clearance := _min_eye_clearance(self)` y publicarlo en `debug_eye_clearance`.
  - `enter(player)`: mantener la firma `void`, pero hacer `return` si no `_can_enter(player)`; fijar `cab_camera_rig.position = _driver_eye.position` y `cab_camera.near = 0,12`, sin mover al jugador a la posición de la cámara (su cuerpo queda oculto donde estaba).
  - `exit()`: usar `_find_ground()` desde `cab_camera_rig.global_position - basis.x * 1,15`, probar el lado opuesto y cancelar con `return` si no hay suelo; llamar a `_restore_player` con la altura devuelta.
  - `_on_cab_activated`: sustituir la distancia al centro del área por `_can_enter(candidate)` (≤3 m a `DoorPoint` + LOS).
  - `_unhandled_input`: en `InputEventMouseMotion`, acumular `_look_yaw/_look_pitch` objetivo sin escribir `cab_camera_rig.rotation` directamente; en `_process`, interpolar `cab_camera_rig.position` hacia `_driver_eye.position` y la rotación hacia los objetivos con `1 - exp(-12.0 * delta)`. Mantener los límites `±0,6` / `±0,36`.
  - Transición de 0,25 s: la posición se fija al ojo al entrar (sin interpolación, para no atravesar la cabina) y solo la rotación se interpola desde la orientación de la cámara del jugador; al salir se invierte esa interpolación antes de devolver el control. Esto cumple «sin salto» sin riesgo de clip.

- [ ] **Step 5: Verificar**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: PASS para los tests nuevos y las comprobaciones de cámara/entrada/salida existentes.

- [ ] **Step 6: Commit**

```bash
git add godot/scenes/vehicles/snowcat.tscn godot/scripts/vehicles/snowcat.gd godot/scripts/player/player.gd godot/tests/smoke.gd
git commit -m "fix: anchor snowcat camera at driver eye and validate entry/exit"
```

---

### Task C: Física y sensación

**Files:**
- Modify: `godot/scripts/vehicles/snowcat.gd:193-306`
- Modify: `godot/tests/smoke.gd` (arena con pendiente, tests de freno y tracción única)
- Test: `godot/tests/smoke.gd`

**Interfaces:**
- Consumes: 6 rayos alineados de la Task B; `TerrainMap.road_factor(x,z)`; `SnowcatAudio.update_state` con la firma nueva de la Task D (en esta tarea se llama con los argumentos viejos; la Task D ajusta la firma y el llamador).
- Produces: `Snowcat.debug_traction_calls: int` (se pone a 0 al entrar en `_integrate_forces` y se incrementa exactamente una vez por tick cuando hay conductor y tracción), `Snowcat.debug_total_spring: float`, `Snowcat.grounded` con umbral de 3 contactos.

- [ ] **Step 1: Escribir los tests que fallan**

En `_test_snowcat`, añadir:
  - Tras un `physics_frame` con conductor y `move_forward` pulsado: `_check(vehicle.debug_traction_calls == 1, ...)`.
  - Pendiente: crear un `StaticBody3D` con `BoxShape3D(80,1,80)` rotado `15°` sobre X en una arena propia, aparcar el snowcat sobre él, acelerar 120 frames y comprobar que avanza cuesta arriba sin rebotar (`position.y` creciente y `grounded` en la mayoría de los frames).
  - Freno: a velocidad >5 m/s, pulsar `jump` 40 frames y comprobar que `linear_velocity.length()` baja al menos un 60 %.
  - Límite: acelerar 300 frames y comprobar `linear_velocity.length() <= max_speed + 1.5` sin recorte brusco (variación por frame < 0,4 m/s).
  - Orugas visuales: tras 60 frames acelerando, comprobar que el `uv_offset.x` del material real de `Track_L` del GLB cambió respecto al inicio.

- [ ] **Step 2: Verificar que fallan**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: FAIL en `debug_traction_calls` (no existe) y en el test de freno.

- [ ] **Step 3: Reescribir `_integrate_forces`**

Mantener la firma `func _integrate_forces(state: PhysicsDirectBodyState3D) -> void`. En el bucle de rayos: calcular compresión, velocidad normal y `spring` como hasta ahora, acumular `total_spring`, contactos por lado y velocidades de oruga; **no** aplicar tracción ni fuerza lateral dentro del bucle. Después del bucle:
  - `factor = lerpf(deep_snow_traction, packed_traction, _track_factor(punto.x, punto.z))` por contacto, acumulando un `factor` medio.
  - `traction = throttle * (engine_force if throttle>0 else reverse_force) * factor * (1 + steer*side*0,8)` calculada **una vez**, proyectada sobre la pendiente con `forward - normal_medio * forward.dot(normal_medio)`.
  - `lateral = -velocidad.dot(right) * lateral_grip`; limitar `|lateral + traction| <= mu * total_spring`, con `mu = lerpf(0,55, 1,0, road_factor(centro))`.
  - Aplicar la fuerza resultante en `Vector3.ZERO` (centro de masa), no en los puntos de contacto, e incrementar `debug_traction_calls`.
  - Anti-roll: para cada par de rayos delantero/trasero, usar la diferencia de compresión izquierda-derecha para aplicar un par opuesto alrededor de `forward`.
  - Tope de rebote: `spring = clampf(spring, 0, suspension_stiffness * 1,2)`, con amortiguación reducida al extenderse.
  - Frenos con conductor: si `braking`, aplicar `-horizontal * brake_force` y `-angular_velocity * brake_torque`; cuando no hay conductor, multiplicar por 2.
  - Límite de velocidad: sustituir la resta directa por una fuerza de arrastre proporcional a `maxf(0, |forward_speed| - limit)`; conservar el recorte directo solo como red de seguridad por encima de `limit + 2,0`.
  - `grounded = contactos >= 3`.
  - `_scroll_track()`: usar `track.material` (el material exportado en el GLB) en lugar de `material_override`, con `material_override` solo como fallback del modelo placeholder; aplicar el mismo criterio a `_update_beacon()`.

- [ ] **Step 4: Verificar**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: PASS, incluidos los 384 checks previos.

- [ ] **Step 5: Commit**

```bash
git add godot/scripts/vehicles/snowcat.gd godot/tests/smoke.gd
git commit -m "fix: apply snowcat traction once per tick and add real brakes"
```

---

### Task D: Audio

**Files:**
- Modify: `godot/scripts/audio/snowcat_audio.gd`
- Modify: `godot/scripts/vehicles/snowcat.gd` (llamada a `update_state` y eventos)
- Modify: `godot/tests/smoke.gd` (tests de bus, volumen y eventos)
- Test: `godot/tests/smoke.gd`

**Interfaces:**
- Consumes: `Snowcat._physics_process` (velocidad, throttle, frenado, contacto).
- Produces: `SnowcatAudio.update_state(engine_on: bool, signed_throttle: float, speed_mps: float, grounded: bool, braking: bool, impact: float) -> void`; `SnowcatAudio.trigger_event(kind: String, strength: float) -> void` con `kind` en `start|stop|door|plow|brake|impact`; `SnowcatAudio._bus_name := "Snowcat"`.

- [ ] **Step 1: Escribir los tests que fallan**

En `_test_snowcat` comprobar:
  - `AudioServer.get_bus_index("Snowcat") >= 0` y `is_equal_approx(AudioServer.get_bus_volume_db(idx), -18.0)`;
  - `stream.max_db == 0.0` y `audio.volume_db <= -6.0`;
  - tras `audio.trigger_event("start", 1.0)` y un `process_frame`, `float(audio.get("_event_gain")) > 0`;
  - tras `vehicle.set_plow_raised(true)` y un frame, `audio` recibió `brake` o `plow` según corresponda; comprobar `_last_event == "plow"`.

- [ ] **Step 2: Verificar que fallan**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: FAIL (bus inexistente, método `trigger_event` inexistente).

- [ ] **Step 3: Implementar el bus y el sintetizador**

En `SnowcatAudio._ready()`: si `AudioServer.get_bus_index("Snowcat") == -1`, `AudioServer.add_bus()`, asignar `set_bus_name`, `set_bus_volume_db(-18)` y añadir `AudioEffectLimiter.new()`; enrutar `_player.bus = "Snowcat"`. Ajustar `volume_db = -6`, `max_db = 0`, `unit_size = 5`, recorte de muestras a ±0,6.
Cambiar `update_state` a la firma de Interfaces; almacenar `_throttle = absf(signed_throttle)`, `_reverse = signed_throttle < 0`, `_braking`, `_impact`. Usar `speed_mps / max_speed` (14) para `speed_norm`, no `/12`.
Motor por capas: rumble 28–70 Hz, gruñido 70–180 Hz con ruido filtrado y ticks; RPM con inercia ~0,4 s derivada de velocidad + acelerador + pendiente; carácter distinto en reversa mediante desplazamiento de fase y armónicos.
Orugas: ruido paso-bajo 300–3000 Hz con grano 4–16 Hz y ganancia por velocidad y `grounded`.
`trigger_event(kind, strength)`: guardar `_last_event`, `_event_gain` y una envolvente de 0,05 s de ataque; la síntesis suma la forma de onda del evento (arranque 0,6 s, apagado, puerta, pala hidráulica, silbido neumático de freno, golpe escalado por impulso). Llamar a `trigger_event` desde `snowcat.gd` en `enter`, `exit`, `set_plow_raised`, cuando `braking` pasa de false a true y en colisiones (`_integrate_forces` con `state.get_contact_impulse`) por encima de un umbral.

- [ ] **Step 4: Verificar por escucha**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd` y después abrir Forward+ real, entrar al snowcat y comprobar que el motor se oye por debajo del viento y que los eventos se distinguen sin clips.
Expected: tests en verde y mezcla cómoda en cabina (sin saturación ni «zumbido» tapando las señales).

- [ ] **Step 5: Commit**

```bash
git add godot/scripts/audio/snowcat_audio.gd godot/scripts/vehicles/snowcat.gd godot/tests/smoke.gd
git commit -m "feat: route snowcat audio through quiet bus with discrete events"
```

---

### Task E: Terreno, montañas y pista

**Files:**
- Modify: `godot/scripts/world/terrain_map.gd:81-243`, `:246-252`, `:282-292`
- Modify: `godot/scripts/world/terrain_builder.gd:112-145`, `:313-341`
- Modify: `godot/scripts/world/base_builder.gd:1036-1148`
- Modify: `godot/tests/smoke.gd` (tests de pista y continuidad)
- Test: `godot/tests/smoke.gd`

**Interfaces:**
- Consumes: `TerrainMap.height_at(x,z)` y `road_factor(x,z)` (firmas sin cambios para callers externos).
- Produces: `TerrainMap.road_points() -> Array` (los 9 `Vector2` de la pista, incluido `GATE_POS`, compartidos por `road_factor`, el generador de cinta y `base_builder.gd`); `TerrainMap.height_for_ring(x: float, z: float, step: float, inner_skip_half: float) -> float`; `TerrainMap.normal_for_ring(x: float, z: float, step: float, inner_skip_half: float) -> Vector3`; nodo `RoadRibbon` (`StaticBody3D`) hijo de `TerrainBuilder`.

- [ ] **Step 1: Escribir los tests que fallan**

En `smoke.gd` añadir:
  - `TerrainMap.road_points().size() == 9` y `road_points()[8] == TerrainMap.GATE_POS`;
  - `TerrainMap.road_factor(GATE.x, GATE.y) >= 0.99` y `road_factor` a 3,0 m del eje ≥0,99, a 4,8 m ≤0,1;
  - muestrear la polilínea cada 2 m y comprobar `absf(height_at(p) - height_at(p+2m)) < 1,5` en todo el tramo;
  - `absf(TerrainMap.height_for_ring(480, -300, 48, 480) - TerrainMap.height_at(480, -300)) < 1,0` (costura sin salto);
  - `TerrainBuilder` instanciado en una arena tiene un nodo `RoadRibbon` con `CollisionShape3D.shape` de tipo `ConcavePolygonShape3D` y no vacío.

- [ ] **Step 2: Verificar que fallan**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: FAIL por métodos inexistentes y por `road_factor` en GATE.

- [ ] **Step 3: Suavizar cumbres y pista en `terrain_map.gd`**

Extraer el cuerpo de `height_at` a `static func _height_detail(x: float, z: float, fine_weight: float) -> float`; `height_at(x,z)` llama con `1.0`. Multiplicar por `fine_weight` las contribuciones de `drift_val`, `hills_val`, `gully_val` y `ridge_val`, conservando las variantes `*_wide` para el resto.
Cambiar exponentes: `gully_exp = lerpf(1,12, 1,05, wide_t)`, `ridge_exp = lerpf(1,18, 1,05, wide_t)`, cordón `pow(rim_t, 1,12)`, picos `1,55 → 1,3` y espolón `1,5 → 1,3`.
`_road_elevation`: sustituir el salto en `d < 46` por `var inner := _smoothstep(46, 68, d)` e `lerpf(-0,18, valor_calculado, inner)`.
`road_factor`: usar `road_points()` y `_smoothstep(5,0, 3,0, min_d)` (6 m de calzada + transición hasta 10 m).
En `height_at`, cambiar `road * 0,85` por `road * 1,0`.
Añadir `height_for_ring` y `normal_for_ring` con `fine = 1 - _smoothstep(12,48,step)` y `seam = 1 - _smoothstep(inner_skip_half, inner_skip_half + 2*step, maxf(absf(x), absf(z)))`, interpolando hacia `height_at`; `normal_for_ring` usa `eps = step`.

- [ ] **Step 4: Generar la cinta con colisión**

En `terrain_builder.gd::_build_quad_mesh`, usar `TerrainMap.height_for_ring(x,z,step,inner_skip_half)` y `normal_for_ring(...)` en lugar de `height_at`/`normal_at`.
Añadir `_build_road_ribbon() -> void`, llamada al final de `_ready()`: muestrear `TerrainMap.road_points()` cada 2 m, construir una tira de 8 m de ancho con vértices a `height_at(centro ± 4m)` y una `ArrayMesh`; crear `RoadRibbon` (`StaticBody3D`, layer 1) con `ConcavePolygonShape3D` a partir de los mismos triángulos, sin sombras proyectadas.

- [ ] **Step 5: Reubicar props**

En `base_builder.gd`, reemplazar la lista local `road_pts` por `TerrainMap.road_points()`; pasar los offsets de farolas y bermas de `5,2` a `6,2` y los de estacas de `4,8` a `6,0`, actualizando sus cajas de colisión. Comprobar que mojones y barreras siguen con `road_factor < 0,1` en sus posiciones.

- [ ] **Step 6: Verificar**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd` y captura Forward+ de `base-exterior.png` comparada con `references/art-direction/base-exterior.png`.
Expected: tests en verde; cumbres redondeadas, pista continua y sin props en el carril.

- [ ] **Step 7: Commit**

```bash
git add godot/scripts/world/terrain_map.gd godot/scripts/world/terrain_builder.gd godot/scripts/world/base_builder.gd godot/tests/smoke.gd
git commit -m "feat: round alpine ridges and build a drivable snowcat road ribbon"
```

---

### Task F: Verificación final y documentación

**Files:**
- Modify: `godot/AGENTS.md:32`
- Modify: `godot/docs/ASSETS.md`, `godot/docs/SNOWCAT_INTEGRATION.md`, `godot/docs/TASKS.md`
- Modify: `godot/tests/smoke.gd`
- Test: `godot/tests/smoke.gd`

**Interfaces:**
- Consumes: todas las tareas anteriores.
- Produces: `smoke.gd` con el número final de checks; docs actualizados; captura Forward+ del snowcat en garaje y en pista.

- [ ] **Step 1: Escribir el test de presupuesto**

Añadir en `_test_snowcat`: `_check(int(budget["triangles"]) < 20000 and int(budget["draw_calls"]) < 6, ...)` para el vehículo, y una comprobación global de que el total de la escena sigue `< 600000` tris y `< 1000` draws.

- [ ] **Step 2: Verificar que falla**

Run: `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: FAIL si el GLB supera 20k tris o la escena supera el presupuesto global.

- [ ] **Step 3: Actualizar documentación**

`godot/AGENTS.md`: `150k → 600k` ya aplicado (cifra vigente). `ASSETS.md` §5/§6/§7 con el estado real del modelo, `DriverEye`, audio y presupuesto. `SNOWCAT_INTEGRATION.md`: añadir sección de rediseño con la lista de comprobaciones por escucha y el resultado de Forward+. `TASKS.md`: marcar Hito 8 y Hito 12 como completados si las verificaciones pasan.

- [ ] **Step 4: Verificación completa**

Run: `$GODOT --headless --path godot --import` y `$GODOT --headless --path godot --script res://tests/smoke.gd`
Expected: sin errores; todos los checks en verde; captura Forward+ sin sombras negras en la nieve ni cámara dentro del snowcat.

- [ ] **Step 5: Commit**

```bash
git add godot/AGENTS.md godot/docs/ASSETS.md godot/docs/SNOWCAT_INTEGRATION.md godot/docs/TASKS.md godot/tests/smoke.gd
git commit -m "docs: record snowcat redesign and final verification"
```
