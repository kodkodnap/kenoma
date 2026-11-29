extends SceneTree
## Smoke test de los hitos 0–6:
## godot --headless --path . --script res://tests/smoke.gd

class ContactStub extends Object:
	var impulses: Array[Vector3] = []

	func get_contact_count() -> int:
		return impulses.size()

	func get_contact_impulse(index: int) -> Vector3:
		return impulses[index]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var failures: Array[String] = []

	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("FALLO: no se pudo cargar scenes/main.tscn")
		quit(1)
		return

	var main := packed.instantiate()
	root.add_child(main)
	await process_frame
	await physics_frame

	var player := main.get_node_or_null("Player") as Player
	var machine := main.get_node_or_null("TestMachine") as TestMachine
	var power := main.get("power") as PowerSystem
	var signals := main.get("signals") as SignalSystem
	var console := main.get_node_or_null("SignalConsole") as SignalConsole
	var cycle := main.get("cycle") as DailyCycle
	var cycle_console := main.get_node_or_null("CycleConsole") as CycleConsole
	var hud := main.get_node_or_null("HUD") as Hud
	var test_item := main.get_node_or_null("TestItem") as Grabbable
	var test_panel := main.get_node_or_null("TestPanel") as ScreenPanel
	var director := main.get_node_or_null("EventDirector") as EventDirector
	var base := main.get_node_or_null("Base")

	_check(player != null, "Player es CharacterBody3D", failures)
	_check(machine != null, "TestMachine presente", failures)
	_check(power != null, "PowerSystem presente", failures)
	_check(hud != null, "HUD presente", failures)
	_check(test_item != null, "item de prueba presente", failures)
	_check(test_panel != null, "panel de prueba presente", failures)
	_check(director != null, "EventDirector presente", failures)

	if player == null or machine == null or power == null or hud == null:
		_finish(failures)
		return

	_check(player.balance != null, "balance.tres cargado", failures)
	_check(player.get_node_or_null("Head/Camera3D") is Camera3D, "cámara en Head", failures)
	_check(player.flashlight is SpotLight3D and player.flashlight.light_energy > 0.0, "linterna encendida", failures)
	var base_collision := base.get_node_or_null("Collision") as StaticBody3D if base != null else null
	_check(base_collision != null and base_collision.get_child_count() > 0,
		"suelo con colisión", failures)
	_check(main.get_node_or_null("PerfOverlay") != null, "overlay de rendimiento presente", failures)
	_check(machine.definition != null, "definición de máquina cargada", failures)

	var gamepad_actions := ["move_forward", "move_back", "move_left", "move_right", "sprint",
			"jump", "crouch", "flashlight", "interact", "drop", "toggle_test_panel",
			"look_left", "look_right", "look_up", "look_down"]
	var missing_gamepad: Array[String] = []
	for action in gamepad_actions:
		if not InputMap.has_action(action):
			missing_gamepad.append(action)
			continue
		var has_pad := false
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadMotion or event is InputEventJoypadButton:
				has_pad = true
				break
		if not has_pad:
			missing_gamepad.append(action)
	_check(missing_gamepad.is_empty(), "mando: acciones mapeadas " + str(missing_gamepad), failures)

	# Hito 1: contrato de movimiento, stamina y linterna.
	var balance := player.balance
	_check(is_equal_approx(_number(balance, "walk_speed", 0.0), 4.0), "balance: andar 4 m/s", failures)
	_check(is_equal_approx(_number(balance, "sprint_speed", 0.0), 8.0), "balance: correr 8 m/s", failures)
	_check(is_equal_approx(_number(balance, "crouch_speed", 0.0), 1.5), "balance: agachado 1.5 m/s", failures)
	_check(player.get("stamina") != null, "jugador expone stamina", failures)
	_check(player.get("crouched") != null, "jugador expone estado agachado", failures)
	_check(player.get("battery") != null, "jugador expone batería de linterna", failures)
	_check(hud.get("vitals") is Label, "HUD tiene panel de vitales", failures)

	# Hito 1: movimiento, stamina, agacharse y salto.
	var walk_speed := await _measure_speed(player, "")
	_check(walk_speed > 3.7 and walk_speed < 4.3, "andar a ~4 m/s", failures)

	var stamina_before := player.stamina
	var sprint_speed := await _measure_speed(player, "sprint")
	_check(sprint_speed > 7.5, "correr a ~8 m/s", failures)
	_check(player.stamina < stamina_before, "correr consume stamina", failures)

	player.stamina = 10.0
	var tired_speed := await _measure_speed(player, "sprint")
	_check(tired_speed < 5.0, "stamina baja bloquea correr", failures)

	player.stamina = 40.0
	_reset_player(player, Vector3(10.5, 0.05, 0.0))
	for i in 30:
		await physics_frame
	_check(player.stamina > 40.0, "stamina se recupera al parar", failures)

	player.stamina = 100.0
	_reset_player(player, Vector3(10.5, 0.05, 0.0))
	Input.action_press("crouch")
	for i in 3:
		await physics_frame
	var collision := player.get_node("Collision") as CollisionShape3D
	_check(player.crouched, "agacharse activa el estado", failures)
	_check(player.head.position.y < 1.3, "agacharse baja la cámara", failures)
	_check((collision.shape as CapsuleShape3D).height < 1.5, "agacharse reduce la cápsula", failures)
	Input.action_release("crouch")
	for i in 3:
		await physics_frame
	_check(not player.crouched, "soltar agacharse se pone de pie", failures)

	var crouch_speed := await _measure_speed(player, "crouch")
	_check(crouch_speed < 2.2, "agachado a ~1.5 m/s", failures)

	_reset_player(player, Vector3(10.5, 0.05, 0.0))
	for i in 5:
		await physics_frame
	var jump_start := player.global_position.y
	Input.action_press("jump")
	await physics_frame
	Input.action_release("jump")
	for i in 5:
		await physics_frame
	_check(player.global_position.y > jump_start + 0.04, "el jugador salta", failures)

	_reset_player(player, Vector3(17.5, 0.05, 4.5))
	Input.action_press("move_right")
	for i in 40:
		await physics_frame
	Input.action_release("move_right")
	_check(player.global_position.x < 19.2, "el jugador no atraviesa la pared", failures)

	player.stamina = 42.0
	hud._refresh_vitals()
	_check(hud.vitals.text.contains("42"), "HUD muestra la stamina", failures)
	_check(hud.vitals.text.contains("Linterna"), "HUD muestra la linterna", failures)
	player.stamina = 100.0

	# La linterna es la del prototipo: se conserva y se comprueba que sigue funcionando.
	var light := player.flashlight
	var light_was_on := light.visible
	var toggle := InputEventKey.new()
	toggle.physical_keycode = KEY_F
	toggle.pressed = true
	player._unhandled_input(toggle)
	_check(light.visible != light_was_on, "F enciende y apaga la linterna", failures)
	player._unhandled_input(toggle)
	player.battery = 0.001
	light.visible = true
	player._process(1.0)
	_check(player.battery == 0.0 and not light.visible, "la linterna se apaga sin batería", failures)
	player.battery = 1.0
	light.visible = true

	_reset_player(player, Vector3(10.5, 0.05, 2.0))
	for i in 2:
		await physics_frame

	var start := player.global_position
	Input.action_press("move_forward")
	for i in 30:
		await physics_frame
	Input.action_release("move_forward")
	_check(player.global_position.distance_to(start) > 0.5, "el jugador se mueve con WASD", failures)

	# Interruptor: foco por raycast y mantener E.
	_stand_and_aim(player, machine.switch_interactable, 1.5)
	for i in 3:
		await physics_frame
	_check(player.current_interactable == machine.switch_interactable, "raycast enfoca el interruptor", failures)
	_check(hud.prompt.text.contains("Mantén"), "HUD pide mantener para el interruptor", failures)

	# Fix round 1: un sólido a <0,5 m del centro también bloquea el foco.
	var focus_target := machine.switch_interactable
	var focus_cam_pos := player.camera.global_position
	var near_solid := StaticBody3D.new()
	var near_solid_shape := CollisionShape3D.new()
	var near_solid_box := BoxShape3D.new()
	near_solid_box.size = Vector3(0.2, 0.2, 0.2)
	near_solid_shape.shape = near_solid_box
	near_solid.add_child(near_solid_shape)
	main.add_child(near_solid)
	near_solid.global_position = focus_target.global_position + (
		focus_cam_pos - focus_target.global_position).normalized() * 0.35
	for i in 3:
		await physics_frame
	_check(player.current_interactable != focus_target,
		"un sólido a 0,35 m del centro del interruptor bloquea el foco", failures)
	near_solid.queue_free()
	for i in 3:
		await physics_frame
	_check(player.current_interactable == focus_target,
		"retirar el sólido restaura el foco del interruptor", failures)

	Input.action_press("interact")
	for i in 90:
		await physics_frame
	Input.action_release("interact")
	await physics_frame
	_check(machine.state == Machine.State.ON, "mantener E enciende la máquina", failures)

	var heat_before := machine.heat
	for i in 30:
		await physics_frame
	_check(machine.heat > heat_before, "la máquina calienta encendida", failures)

	machine.heat = machine.definition.max_heat - 0.1
	for i in 5:
		await physics_frame
	_check(machine.state == Machine.State.OVERHEATED, "sobrecalentamiento apaga la máquina", failures)
	_check(not machine.switch_interactable.enabled, "interruptor bloqueado tras la avería", failures)

	machine.heat = 0.0
	for i in 2:
		await physics_frame
	_check(machine.can_reset(), "la máquina fría permite reinicio", failures)
	_check(machine.button_interactable.enabled, "botón de reinicio habilitado", failures)

	# Botón: reinicio instantáneo.
	_stand_and_aim(player, machine.button_interactable, 1.5)
	for i in 3:
		await physics_frame
	_check(player.current_interactable == machine.button_interactable, "raycast enfoca el botón", failures)
	Input.action_press("interact")
	await physics_frame
	Input.action_release("interact")
	await physics_frame
	_check(machine.state == Machine.State.OFF, "el botón reinicia tras enfriar", failures)

	# Perilla: cambia de modo.
	_stand_and_aim(player, machine.knob_interactable, 1.5)
	for i in 3:
		await physics_frame
	_check(player.current_interactable == machine.knob_interactable, "raycast enfoca la perilla", failures)
	var mode_before := machine.mode
	Input.action_press("interact")
	await physics_frame
	Input.action_release("interact")
	await physics_frame
	_check(machine.mode != mode_before, "la perilla cambia de modo", failures)

	# Hito 4: el circuito de Calculations alimenta la máquina de prueba.
	machine.toggle_power()
	_check(machine.state == Machine.State.ON, "la máquina enciende de nuevo", failures)
	power.set_circuit_enabled(PowerSystem.Circuit.CALCULATIONS, false)
	await physics_frame
	_check(machine.state == Machine.State.NO_POWER,
		"apagar Calculations deja la máquina sin energía", failures)
	power.set_circuit_enabled(PowerSystem.Circuit.CALCULATIONS, true)
	await physics_frame
	_check(machine.state == Machine.State.OFF, "al volver el circuito la máquina queda apagada", failures)

	# Hito 2: ítems, inventario y contenedores por volumen.
	var item_def := load("res://data/items/test_item.tres") as ItemDef
	_check(item_def != null and item_def.volume > 0.0, "ItemDef de prueba cargado", failures)
	_check(is_equal_approx(_number(balance, "inventory_capacity", 0.0), 24.0),
		"balance: capacidad de inventario 24", failures)

	var bag := Inventory.new(6.0)
	_check(bag.add(item_def), "el inventario acepta un ítem que cabe", failures)
	_check(not bag.add(item_def), "el inventario rechaza un ítem que no cabe", failures)
	_check(bag.items.size() == 1 and is_equal_approx(bag.total_volume(), item_def.volume),
		"el inventario conserva solo el ítem aceptado", failures)

	var container := ItemContainer.new()
	container.capacity = 4.0
	main.add_child(container)
	await process_frame
	_check(container.inventory != null, "Container crea su inventario", failures)
	_check(container.add_item(item_def), "Container acepta el ítem que cabe", failures)
	_check(not container.add_item(item_def), "Container rechaza el ítem que no cabe", failures)
	_check(container.remove_item(item_def) and container.inventory.items.is_empty(),
		"Container permite sacar el ítem", failures)

	# Hito 2: agarrar, rotar, soltar y lanzar.
	_check(test_item.item == item_def, "el ítem de prueba referencia su ItemDef", failures)
	_reset_player(player, Vector3(14.0, 0.05, 3.7))
	_stand_and_aim(player, test_item.interactable, 1.2, 0.05)
	for i in 3:
		await physics_frame
	_check(player.current_interactable == test_item.interactable,
		"raycast enfoca el ítem agarrable", failures)
	Input.action_press("interact")
	await physics_frame
	Input.action_release("interact")
	await physics_frame
	_check(player.held == test_item and test_item.freeze, "E agarra el ítem", failures)

	var rotation_before := test_item.rotation
	var right_press := InputEventMouseButton.new()
	right_press.button_index = MOUSE_BUTTON_RIGHT
	right_press.pressed = true
	player._unhandled_input(right_press)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(120.0, 0.0)
	player._unhandled_input(motion)
	var right_release := InputEventMouseButton.new()
	right_release.button_index = MOUSE_BUTTON_RIGHT
	right_release.pressed = false
	player._unhandled_input(right_release)
	_check(test_item.rotation != rotation_before, "el ítem agarrado rota con el ratón", failures)

	player.drop_held(0.0)
	await physics_frame
	_check(player.held == null and not test_item.freeze, "soltar devuelve el ítem a la física", failures)

	player.grab(test_item)
	await physics_frame
	player.drop_held(8.0)
	await physics_frame
	_check(test_item.linear_velocity.length() > 2.0, "lanzar aplica impulso", failures)

	# Hito 2: panel con SubViewport, sin pausar el mundo.
	_check(test_panel.viewport is SubViewport, "el panel usa SubViewport", failures)
	_check(not test_panel.is_open, "el panel empieza cerrado", failures)
	test_panel.open()
	_check(test_panel.is_open and test_panel.visible, "el panel se abre", failures)
	_check(not paused, "abrir el panel no pausa el mundo", failures)
	test_panel.test_button.emit_signal("pressed")
	_check(test_panel.test_count == 1, "el panel opera su botón", failures)
	test_panel.close()
	_check(not test_panel.is_open and not test_panel.visible, "el panel se cierra", failures)

	# Hito 2: HUD de inventario.
	_check(hud.inventory_label is Label, "HUD tiene inventario", failures)
	player.inventory.add(item_def)
	await process_frame
	_check(hud.inventory_label.text.contains("4.0"), "el HUD muestra el volumen del inventario", failures)
	player.inventory.clear()
	await process_frame
	_check(hud.inventory_label.text.contains("0"), "el HUD se vacía con el inventario", failures)

	# Hito 2: bases de entidad y eventos, sin IA.
	var entity_def := EntityDef.new()
	entity_def.id = &"test_entity"
	entity_def.display_name = "Entidad de prueba"
	entity_def.max_health = 10.0
	var entity := Entity.new()
	main.add_child(entity)
	entity.setup(entity_def)
	_check(entity.definition == entity_def, "Entity recibe su EntityDef", failures)
	entity.activate()
	_check(entity.active, "Entity se activa", failures)
	entity.deactivate()
	_check(not entity.active, "Entity se desactiva", failures)
	entity.queue_free()

	var event_def := EventDef.new()
	event_def.id = &"test_event"
	event_def.display_name = "Evento de prueba"
	event_def.duration = 1.0
	director.events.append(event_def)
	_check(director.trigger(&"test_event"), "EventDirector inicia un evento", failures)
	_check(director.active_event == event_def, "EventDirector guarda el evento activo", failures)
	_check(not director.trigger(&"test_event"), "EventDirector no solapa eventos", failures)
	director.finish_current()
	_check(director.active_event == null, "EventDirector cierra el evento", failures)

	# Hito 3 / Prototipo Base Kenoma: zonas, props, recorrido y presupuesto.
	_check(base != null, "Base Kenoma presente", failures)
	if base != null:
		var zones_variant: Variant = base.get("zones")
		var zones: Dictionary = zones_variant if zones_variant is Dictionary else {}
		var required_zones := [
			&"signal", &"drone_terrace", &"upper_hall", &"server_room", &"living", &"bath",
			&"garage", &"lobby", &"storage_ground", &"stairwell", &"power_room",
			&"entrance", &"alt_drop_zone", &"roof_access", &"roof",
		]
		var missing: Array[String] = []
		var unlit: Array[String] = []
		for id in required_zones:
			var marker := zones.get(id) as Node3D
			if marker == null:
				missing.append(String(id))
			elif marker.get_node_or_null("Light") == null:
				unlit.append(String(id))
		_check(missing.is_empty(), "zonas requeridas presentes " + str(missing), failures)
		_check(unlit.is_empty(), "todas las zonas tienen luz " + str(unlit), failures)
		_check(int(base.get("room_count")) >= 11, "la base tiene al menos 11 zonas arquitectónicas", failures)

		_check(get_nodes_in_group("server_placeholder").size() == 30,
			"30 servidores placeholder", failures)
		_check(get_nodes_in_group("signal_panel").size() == 4,
			"4 paneles de la estación de señales", failures)
		_check(get_nodes_in_group("transformer").size() == 3,
			"3 transformadores exteriores", failures)
		_check(get_nodes_in_group("satellite_dish").size() == 24,
			"24 platos de satélite", failures)
		_check(get_nodes_in_group("coordinate_radar").size() == 3,
			"3 radares de coordenadas", failures)
		_check(get_nodes_in_group("wind_turbine").size() == 4,
			"4 turbinas eólicas", failures)
		var turbines_enterradas := 0
		for turbina_variant in get_nodes_in_group("wind_turbine"):
			var turbina := turbina_variant as Node3D
			var tp := turbina.global_position
			var ray := PhysicsRayQueryParameters3D.create(
				Vector3(tp.x, 1000.0, tp.z), Vector3(tp.x, -1000.0, tp.z))
			var hit := root.world_3d.direct_space_state.intersect_ray(ray)
			var collider := hit.get("collider") as Node
			if collider != null and collider.name == "TerrainCollision" \
					and absf(float(hit["position"].y) - tp.y) > 3.0:
				turbines_enterradas += 1
		_check(turbines_enterradas == 0,
			"las turbinas se asientan sobre la superficie del terreno", failures)
		_check(get_nodes_in_group("radio_tower").size() == 1,
			"torre de radio presente", failures)
		_check(get_nodes_in_group("breaker").size() == 1, "breaker presente", failures)
		_check(get_nodes_in_group("lockers").size() == 1, "taquillas presentes", failures)
		var garage_snowcat := base.get_node_or_null("Snowcat") as Snowcat
		_check(garage_snowcat != null and get_nodes_in_group("snowcat").size() == 1,
			"snowcat real presente en el garaje", failures)
		if garage_snowcat != null:
			_check(absf(garage_snowcat.position.x - 10.5) < 0.1
				and absf(garage_snowcat.position.z + 16.8) < 0.1
				and garage_snowcat.position.y > 0.3 and garage_snowcat.position.y < 0.9
				and garage_snowcat.grounded,
				"Snowcat aparcado a altura de suspensión en el garaje", failures)
		_check(get_nodes_in_group("snowcat_placeholder").is_empty(),
			"el garaje no conserva el snowcat placeholder", failures)
		_check(get_nodes_in_group("printer_placeholder").size() == 1, "impresora matricial placeholder presente", failures)
		_check(get_nodes_in_group("drone_pad").size() == 1, "plataforma de dron en terraza presente", failures)

		var breaker := base.get_node_or_null("Breaker") as Node3D
		_check(breaker != null and breaker.global_position.y < -3.0,
			"el breaker está en el sótano", failures)
		var stairs_up := base.get_node_or_null("StairsUp") as StaticBody3D
		var stairs_down := base.get_node_or_null("StairsDown") as StaticBody3D
		_check(stairs_up != null and stairs_up.get_node_or_null("Collision") is CollisionShape3D,
			"rampa superior con colisión", failures)
		_check(stairs_down != null and stairs_down.get_node_or_null("Collision") is CollisionShape3D,
			"rampa del sótano con colisión", failures)
		_check(base.get_node_or_null("RoofRamp") is StaticBody3D,
			"rampa al tejado presente", failures)

		# Ventanal panorámico en voladizo elevado (+1.6 m sobre el garaje), cristal sólido y detalle de señales.
		var signal_window := base.get_node_or_null("SignalWindow") as Node3D
		_check(signal_window != null
				and float(signal_window.get_meta("width", 0.0)) >= 15.0
				and absf(signal_window.global_position.z - (-29.0)) < 0.5
				and signal_window.global_position.y > 7.5,
			"ventanal panorámico elevado de al menos 15 m en z=-29", failures)
		var glass_ray := PhysicsRayQueryParameters3D.create(
			Vector3(-8.5, 8.4, -27.5), Vector3(-8.5, 8.4, -30.5), 1)
		glass_ray.collide_with_bodies = true
		glass_ray.collide_with_areas = false
		var glass_hit := player.get_world_3d().direct_space_state.intersect_ray(glass_ray)
		var glass_hit_pos: Vector3 = glass_hit.get("position", Vector3.ZERO)
		_check(not glass_hit.is_empty() and absf(glass_hit_pos.z - (-29.0)) < 0.15,
			"el cristal del ventanal bloquea el paso con colisión física", failures)
		_check(get_nodes_in_group("signal_room_detail").size() >= 6,
			"detalle de la sala de señales con al menos 6 nodos", failures)
		_check(get_nodes_in_group("signal_panel").size() == 4,
			"4 paneles junto al ventanal", failures)

		# Terreno terraformado del valle: malla, colisión, relieve frontal, rocas facetadas y pinos.
		var terrain := base.get_node_or_null("Terrain") as TerrainBuilder
		var terrain_col := terrain.get_node_or_null("TerrainCollision") as StaticBody3D if terrain != null else null
		_check(terrain != null and terrain_col != null and terrain_col.get_child_count() > 0,
			"terreno terraformado con colisión", failures)
		_check(TerrainMap.height_at(TerrainMap.PEAK_CENTER.x, TerrainMap.PEAK_CENTER.y) > 65.0,
			"pico lejano del radar elevado (>65 m) sobre el valle", failures)
		_check(TerrainMap.height_at(10.5, -29.0) < 0.3
				and TerrainMap.height_at(18.0, -2.0) < -4.5,
			"explanada del garaje y vaciado del sótano en cota", failures)
		var min_valley_y := 9999.0
		var max_valley_y := -9999.0
		for vx in [-120.0, -60.0, 0.0, 60.0, 120.0]:
			for vz in [-70.0, -105.0, -140.0]:
				var vy := TerrainMap.height_at(vx, vz)
				min_valley_y = minf(min_valley_y, vy)
				max_valley_y = maxf(max_valley_y, vy)
		_check((max_valley_y - min_valley_y) > 8.0,
			"el valle frontal tiene relieve orgánico (rango=%.1f m)" % (max_valley_y - min_valley_y), failures)
		var rock_outcrops := base.get_node_or_null("RockOutcrops") as MultiMeshInstance3D
		_check(rock_outcrops != null and rock_outcrops.multimesh != null
				and rock_outcrops.multimesh.instance_count >= 40,
			"afloramientos de granito facetado presentes (%d)" % (
				rock_outcrops.multimesh.instance_count if rock_outcrops != null and rock_outcrops.multimesh != null else 0), failures)
		var kit_root := base.get_node_or_null("SignalWingKit")
		var pine_count := 0
		var has_lod0 := false
		var has_lod1 := false
		if kit_root != null:
			for child in kit_root.get_children():
				if not child is MultiMeshInstance3D:
					continue
				var name_str := String(child.name)
				if not name_str.begins_with("P4_pine_"):
					continue
				var mm := (child as MultiMeshInstance3D).multimesh
				if mm == null:
					continue
				pine_count += mm.instance_count
				has_lod0 = has_lod0 or name_str.contains("LOD0")
				has_lod1 = has_lod1 or name_str.contains("LOD1")
		_check(pine_count >= 400 and has_lod0 and has_lod1,
			"bosque alpino de abetos con LOD0/LOD1 y al menos 400 árboles", failures)

		var window_budget := _count_budget(main)
		_check(int(window_budget.get("draws", 0)) < 1000,
			"presupuesto del ventanal: menos de 1000 draw calls", failures)
		_check(int(window_budget.get("triangles", 0)) < 600000,
			"presupuesto del ventanal: menos de 600k triángulos", failures)

		# Recorrido real: pasillo principal y subida por el puente a Sala de Control de Señales.
		_reset_player(player, Vector3(-7.5, 4.45, -9.5))
		for i in 2:
			await physics_frame
		Input.action_press("move_forward")
		for i in 85:
			await physics_frame
		Input.action_release("move_forward")
		_check(player.global_position.z < -13.0 and player.global_position.y > 4.7,
			"se sube a la sala de señales elevada desde el pasillo", failures)

		_reset_player(player, Vector3(-17.0, 4.45, -9.5))
		for i in 2:
			await physics_frame
		Input.action_press("move_right")
		for i in 70:
			await physics_frame
		Input.action_release("move_right")
		_check(player.global_position.x > -13.5, "el pasillo principal es recorrible", failures)

		# Rampas: subir a la planta alta, bajar al sótano y subir al tejado.
		_reset_player(player, Vector3(21.5, 0.05, 0.0))
		for i in 2:
			await physics_frame
		Input.action_press("move_right")
		for i in 200:
			await physics_frame
		Input.action_release("move_right")
		_check(player.global_position.y > 3.8,
			"la rampa sube a la planta superior (y=%.2f)" % player.global_position.y, failures)

		_reset_player(player, Vector3(21.5, 0.05, -4.5))
		for i in 2:
			await physics_frame
		Input.action_press("move_right")
		for i in 200:
			await physics_frame
		Input.action_release("move_right")
		_check(player.global_position.y < -3.8,
			"la rampa baja al sótano (y=%.2f)" % player.global_position.y, failures)

		_reset_player(player, Vector3(33.5, 4.45, 4.8))
		for i in 2:
			await physics_frame
		Input.action_press("move_left")
		for i in 200:
			await physics_frame
		Input.action_release("move_left")
		_check(player.global_position.y > 8.2,
			"la rampa sube al tejado (y=%.2f)" % player.global_position.y, failures)

		var budget := _count_budget(main)
		_check(int(budget.get("triangles", 0)) < 600000,
			"presupuesto: menos de 600k triángulos (%d)" % int(budget.get("triangles", 0)), failures)
		_check(int(budget.get("draws", 0)) < 1000,
			"presupuesto: menos de 1000 draw calls (%d)" % int(budget.get("draws", 0)), failures)

		# Clima alpino, viento ambiental y niebla volumétrica ligera.
		var wind := main.get_node_or_null("AmbientWind") as AmbientWind
		var snow := main.get_node_or_null("SnowWeather") as SnowWeather
		var world_env := main.get_node_or_null("WorldEnvironment") as WorldEnvironment
		_check(BaseLayout.is_indoors(Vector3(-8.5, 7.6, -20.0))
				and not BaseLayout.is_indoors(Vector3(10.5, 6.0, -19.2))
				and not BaseLayout.is_indoors(Vector3(0.0, 2.0, -60.0)),
			"BaseLayout.is_indoors distingue interior de terraza y exterior", failures)
		_check(wind != null and wind.get_node_or_null("WindStream") is AudioStreamPlayer,
			"AmbientWind presente con AudioStreamGenerator", failures)
		if wind != null:
			_reset_player(player, Vector3(-8.5, 6.05, -20.0))
			await process_frame
			wind._process(0.5)
			var indoors_muffle := wind.current_muffle()
			var detected_indoors := wind.is_camera_indoors()
			_reset_player(player, Vector3(0.0, 2.0, -65.0))
			await process_frame
			wind._process(0.5)
			_check(detected_indoors and not wind.is_camera_indoors()
					and indoors_muffle > 0.65 and wind.current_muffle() < 0.35,
				"AmbientWind atenúa dentro de la base (%.2f) y abre fuera (%.2f)" % [
					indoors_muffle, wind.current_muffle()], failures)
			_reset_player(player, Vector3(-8.5, 6.05, -16.8))
			await process_frame
		_check(snow != null and snow.emitting and snow.amount >= 500
				and snow.draw_pass_1 != null and not snow.local_coords,
			"SnowWeather GPUParticles3D activa en mundo abierto", failures)
		if snow != null:
			snow._process(0.016)
			_check(snow.global_position.distance_to(
					player.camera.global_position + Vector3(0.0, SnowWeather.EMITTER_HEIGHT_OFFSET, 0.0)) < 0.5,
				"SnowWeather sigue a la cámara activa", failures)
		_check(world_env != null and world_env.environment != null
				and world_env.environment.volumetric_fog_enabled
				and world_env.environment.volumetric_fog_density > 0.0
				and world_env.environment.volumetric_fog_density <= 0.02,
			"niebla volumétrica ligera activada en WorldEnvironment", failures)
		_check(world_env != null and world_env.environment != null
				and world_env.environment.ssao_enabled
				and world_env.environment.glow_enabled,
			"SSAO y Glow activados en WorldEnvironment", failures)

	# Hito 4: energía, transformadores, breakers y apagón.
	_check(hud.power_label is Label, "HUD tiene panel de red", failures)
	hud._refresh_power()
	_check(hud.power_label.text.contains("Estabilidad"), "el HUD muestra la estabilidad", failures)
	_check(is_equal_approx(balance.transformer_capacity_w, 1200.0),
		"balance: 1200 W por transformador", failures)
	_check(balance.transformer_count == 3, "balance: 3 transformadores", failures)
	_check(balance.power_circuit_draws.size() == PowerSystem.CIRCUIT_COUNT,
		"balance: una carga por circuito", failures)

	# Núcleo puro: capacidad, eficiencia y circuitos.
	var plant := PowerSystem.new()
	plant.setup(balance)
	_check(plant.transformer_count() == 3, "PowerSystem crea 3 transformadores", failures)
	_check(plant.circuit_count() == 5, "PowerSystem tiene 5 circuitos", failures)
	_check(plant.efficiency() >= 0.999, "la red arranca sin sobrecarga", failures)
	_check(plant.is_circuit_powered(PowerSystem.Circuit.DOWNLOADING),
		"los circuitos arrancan con energía", failures)

	# Un transformador dañado baja la capacidad y frena los circuitos.
	plant.damage_transformer(0)
	_check(plant.capacity_w() < plant.demand_w(), "un trafo dañado deja la red corta", failures)
	_check(plant.efficiency() < 0.999, "la sobrecarga baja la eficiencia", failures)
	var slow_speed := plant.circuit_speed(PowerSystem.Circuit.DOWNLOADING)
	_check(slow_speed < 0.999, "la sobrecarga frena los circuitos", failures)

	# Apagar Calculations libera energía y acelera el resto.
	plant.set_circuit_enabled(PowerSystem.Circuit.CALCULATIONS, false)
	_check(plant.efficiency() >= 0.999, "apagar Calculations libera energía", failures)
	_check(plant.circuit_speed(PowerSystem.Circuit.DOWNLOADING) > slow_speed,
		"los circuitos restantes se aceleran", failures)
	_check(not plant.is_circuit_powered(PowerSystem.Circuit.CALCULATIONS),
		"el circuito apagado no recibe energía", failures)

	# La sobrecarga sostenida quema un transformador y corta la base.
	plant.set_circuit_enabled(PowerSystem.Circuit.CALCULATIONS, true)
	var stability_before := plant.stability()
	for i in 10:
		plant.tick(1.0)
	_check(plant.stability() < stability_before, "la sobrecarga gasta estabilidad", failures)
	var guard := 0
	while not plant.is_blackout() and guard < 4000:
		plant.tick(1.0)
		guard += 1
	_check(plant.is_blackout(), "estabilidad 0 corta toda la base", failures)
	_check(plant.damaged_transformers() >= 1, "el transformador quemado queda dañado", failures)
	_check(not plant.is_circuit_powered(PowerSystem.Circuit.UTILITIES),
		"en apagón ningún circuito recibe energía", failures)

	# El daño bloquea el rearme; después, dos pulsaciones.
	_check(not plant.press_restart() and plant.is_blackout(),
		"un transformador dañado bloquea el rearme", failures)
	_check(plant.warning().contains("dañado"), "el aviso nombra el transformador dañado", failures)
	plant.repair_all()
	_check(not plant.press_restart(), "la primera pulsación solo arma", failures)
	_check(plant.is_restart_armed(), "el breaker queda armado", failures)
	_check(plant.press_restart() and not plant.is_blackout(),
		"la segunda pulsación rearma la red", failures)
	_check(plant.is_circuit_powered(PowerSystem.Circuit.DOWNLOADING),
		"los circuitos vuelven tras el rearme", failures)

	# Control remoto: 30 s y mejora hasta 1 s.
	var remote := PowerSystem.new()
	remote.setup(balance)
	remote.trigger_blackout()
	_check(is_equal_approx(remote.remote_seconds(), 30.0),
		"el control remoto tarda 30 s", failures)
	_check(remote.start_remote_restart(), "el control remoto arranca en apagón", failures)
	remote.tick(29.0)
	_check(remote.is_blackout(), "a los 29 s sigue el apagón", failures)
	remote.tick(1.1)
	_check(not remote.is_blackout(), "a los 30 s el control remoto rearma", failures)
	remote.upgrade_remote()
	_check(remote.remote_seconds() < 30.0 and remote.remote_seconds() >= 1.0,
		"la mejora reduce el tiempo del control remoto", failures)
	for i in 10:
		remote.upgrade_remote()
	_check(is_equal_approx(remote.remote_seconds(), 1.0),
		"el control remoto llega a 1 s", failures)

	# Consumidores: una carga registrada obedece al circuito.
	var consumer := PowerConsumer.new()
	consumer.draw_w = 100.0
	remote.register_consumer(consumer, PowerSystem.Circuit.UTILITIES)
	_check(consumer.powered, "el consumidor recibe energía del circuito", failures)
	remote.trigger_blackout()
	_check(not consumer.powered, "el apagón deja al consumidor sin energía", failures)
	remote.press_restart()
	remote.press_restart()
	_check(consumer.powered, "el rearme devuelve la energía al consumidor", failures)
	consumer.free()

	# Escena: breaker, transformadores, luces y rearme con el botón rojo.
	var panel := main.find_child("BreakerPanel", true, false) as BreakerPanel
	_check(panel != null and panel.switch_count() == 5, "el breaker tiene 5 circuitos", failures)
	_check(get_nodes_in_group("power_transformer").size() == 3,
		"3 transformadores con interactuable", failures)
	_check(power.is_circuit_powered(PowerSystem.Circuit.UTILITIES),
		"Utilities alimenta las luces", failures)

	if panel != null:
		var switch := panel.get_switch(PowerSystem.Circuit.PLAYING)
		var enabled_before := power.is_circuit_enabled(PowerSystem.Circuit.PLAYING)
		_stand_and_aim(player, switch, 1.2, -4.35)
		for i in 4:
			await physics_frame
		_check(player.current_interactable == switch, "el raycast enfoca un breaker", failures)
		Input.action_press("interact")
		await physics_frame
		Input.action_release("interact")
		await physics_frame
		_check(power.is_circuit_enabled(PowerSystem.Circuit.PLAYING) != enabled_before,
			"E conmuta el circuito", failures)
		power.set_circuit_enabled(PowerSystem.Circuit.PLAYING, enabled_before)

		var zones: Dictionary = base.get("zones")
		var zone_light: Light3D = null
		if not zones.is_empty():
			zone_light = (zones.values()[0] as Node3D).get_node_or_null("Light") as Light3D
		_check(zone_light != null and zone_light.visible,
			"las luces de zona están encendidas", failures)

		var extra_light := get_nodes_in_group("base_light")[0] as Light3D if not get_nodes_in_group("base_light").is_empty() else null
		_check(extra_light != null and extra_light.visible,
			"las luces focales de la base arrancan encendidas", failures)

		power.trigger_blackout()
		await physics_frame
		_check(zone_light != null and not zone_light.visible,
			"el apagón deja la base a oscuras", failures)
		_check(extra_light != null and not extra_light.visible,
			"el apagón apaga también focos y pozos de luz", failures)
		_check(panel.restart_enabled(), "el botón rojo se habilita en apagón", failures)
		_check(not panel.press_restart(), "la primera pulsación del botón arma", failures)
		_check(power.is_restart_armed(), "el botón rojo arma el breaker", failures)
		_check(panel.press_restart() and not power.is_blackout(),
			"dos pulsaciones rearman la base", failures)
		_check(zone_light != null and zone_light.visible
				and extra_light != null and extra_light.visible,
			"las luces vuelven al rearmar", failures)

	# Hito 5: estación de señales.
	_check(signals != null, "SignalSystem presente", failures)
	_check(console != null, "consola de señales presente", failures)
	if signals != null and console != null:
		_check(signals.catalog_size() == 8, "catálogo con 8 señales", failures)
		var relay := signals.select_by_id(&"relay_hum")
		_check(relay != null and relay.condition == SignalSystem.Condition.OK,
			"la señal de prueba es válida", failures)
		_check(signals.radar_bearing(0) != signals.radar_bearing(1),
			"los tres radares dan rumbos distintos", failures)

		signals.set_azimuth(0.0)
		signals.set_elevation(0.0)
		_check(not bool(signals.scan().get("found", true)),
			"el ping falla lejos de la portadora", failures)
		signals.set_azimuth(relay.azimuth)
		signals.set_elevation(relay.elevation)
		_check(bool(signals.scan().get("found", false)),
			"el ping encuentra la portadora", failures)

		_align_signal(signals, relay)
		_check(signals.alignment() >= 0.99, "las seis perillas alinean la señal", failures)
		_check(signals.start_download(), "la descarga arranca alineada", failures)
		signals.tick(8.0)
		_check(signals.download_count() == 1, "la descarga completa una señal", failures)
		_check(signals.quality_of(0) > 0.8, "la calidad depende de la alineación", failures)

		_check(signals.play_copy(0) and signals.is_playing(), "la señal se reproduce", failures)
		signals.stop_playback()
		_check(not signals.is_playing(), "la reproducción se detiene", failures)
		_check(signals.save_copy(0), "la señal se guarda en la base de datos", failures)
		_check(not signals.save_copy(0), "no se guarda dos veces la misma señal", failures)

		var value_before := signals.copy_value(0)
		_check(signals.process_copy(0, 1), "procesa nivel 1", failures)
		_check(not signals.process_copy(0, 3), "no se salta un nivel de procesado", failures)
		_check(signals.process_copy(0, 2), "procesa nivel 2", failures)
		_check(signals.process_copy(0, 3), "procesa nivel 3", failures)
		_check(signals.copy_value(0) > value_before, "procesar sube el valor", failures)

		var disk := signals.export_copy(0)
		_check(int(disk.get("value", 0)) > 0, "exportar a disco calcula el valor", failures)
		var spawned_disk := main.find_child("ExportedDisk0", true, false) as DiskMedia
		_check(spawned_disk != null and spawned_disk.disk_index == 0
				and spawned_disk.global_position.distance_to(Vector3(-2.8, 6.95, -20.5)) < 1.0,
			"export_copy crea el disco físico sobre MesaDiscos sin instanciarlo desde el test", failures)
		var earned := signals.sell_disk(signals.disk_count() - 1)
		_check(earned == int(disk.get("value", 0)) and signals.credits == earned,
			"vender el disco paga créditos", failures)
		var copy_disk := signals.export_copy(0)
		_check(int(copy_disk.get("value", -1)) == 0, "una copia vale 0", failures)

		# Hito 5.6: disco físico y bandeja de señales.
		if signals.disk_count() > 0:
			var disk_index := 0
			var disk_data: Dictionary = signals.disks[disk_index]
			var def_id := str(disk_data.get("def_id", ""))
			var expected_value := int(disk_data.get("value", 0))
			var disk_scene := load("res://scenes/items/disk_media.tscn") as PackedScene
			var dock_script: Variant = load("res://scripts/interaction/disk_dock.gd")
			_check(disk_scene != null, "escena del disco físico cargada", failures)
			_check(dock_script != null, "script de la bandeja cargado", failures)
			if disk_scene != null and dock_script != null:
				var media: Node = disk_scene.instantiate()
				main.add_child(media)
				media.global_position = Vector3(40.0, 8.0, 40.0)
				media.call("setup", signals, disk_index)
				await process_frame
				_check(int(media.get("disk_index")) == disk_index,
					"DiskMedia guarda el índice de disco", failures)
				var plate: Label3D = media.get("label") as Label3D
				_check(plate != null and plate.text.contains(def_id)
						and plate.text.contains("NIVEL")
						and plate.text.contains(str(expected_value)),
					"la etiqueta del disco muestra id, nivel y valor", failures)

				var dock := dock_script.new() as Node
				main.add_child(dock)
				await process_frame
				_check(dock.get("disk") == null, "la bandeja arranca vacía", failures)
				var insert_events: Array[int] = []
				var eject_events: Array[int] = []
				dock.connect("disk_inserted", func(_d: Node) -> void: insert_events.append(1))
				dock.connect("disk_ejected", func(_d: Node) -> void: eject_events.append(1))
				var disk_interact: Interactable = media.get("interactable") as Interactable
				var original_layer := disk_interact.collision_layer if disk_interact != null else 0
				dock.call("insert", media)
				_check(dock.get("disk") == media and not media.visible and insert_events.size() == 1,
					"insert guarda el disco y lo oculta", failures)
				# Fix round 1: insertado no debe ser cogible ni enfocable por el raycast.
				_check(disk_interact != null and not disk_interact.enabled
						and disk_interact.collision_layer == 0,
					"disco insertado deja de ser enfocable", failures)
				await physics_frame
				var ray := PhysicsRayQueryParameters3D.create(
					media.global_position + Vector3.UP,
					media.global_position - Vector3.UP, 2)
				ray.collide_with_areas = true
				ray.collide_with_bodies = false
				var ray_hit := player.get_world_3d().direct_space_state.intersect_ray(ray)
				_check((ray_hit.get("collider") as Object) != disk_interact,
					"el raycast no enfoca el disco insertado", failures)
				dock.call("insert", media)
				_check(insert_events.size() == 1 and dock.get("disk") == media,
					"doble insert no duplica", failures)
				var ejected: Node = dock.call("eject")
				_check(ejected == media and dock.get("disk") == null
						and media.visible and eject_events.size() == 1,
					"eject devuelve el disco y vacía la bandeja", failures)
				_check(disk_interact != null and disk_interact.enabled
						and disk_interact.collision_layer == original_layer,
					"el disco expulsado vuelve a ser enfocable", failures)
				# Fix round 1: un disco agarrado no se inserta (flotaría sin colisionar).
				media.call("grab", player)
				dock.call("insert", media)
				_check(dock.get("disk") == null, "no se inserta un disco agarrado", failures)
				media.call("release")
				media.queue_free()
				dock.queue_free()

		var satellite := signals.select_by_id(&"silent_satellite")
		_align_signal(signals, satellite)
		_check(not signals.start_download(), "un satélite caído no descarga", failures)
		var invalid := signals.select_by_id(&"false_object")
		_align_signal(signals, invalid)
		_check(not signals.start_download(), "un objeto inválido no descarga", failures)

		var weak := signals.select_by_id(&"weak_transmission")
		_align_signal(signals, weak)
		_check(signals.start_download(), "la señal débil arranca", failures)
		signals.tick(8.0)
		_check(signals.quality_of(signals.download_count() - 1) <= 0.45,
			"la señal débil limita la calidad al 45%", failures)

		var storm := signals.select_by_id(&"storm_echo")
		_align_signal(signals, storm)
		_check(signals.start_download(), "la tormenta deja descargar", failures)
		signals.tick(8.0)
		_check(signals.quality_of(signals.download_count() - 1) < storm.quality,
			"la tormenta resta calidad", failures)

		var art := SignalArt.texture_for(relay)
		_check(art is ImageTexture and art.get_width() == 64, "la señal genera su imagen", failures)
		_check(console.tab_count() == 1, "una sola pestaña en terminal", failures)
		console.open_tab(0)
		_check(console.is_open() and console.current_tab() == 0,
			"la consola abre Reproducción", failures)
		console.close()
		_check(not console.is_open(), "la consola se cierra", failures)

		_check(get_nodes_in_group("signal_panel").size() == 4, "4 paneles físicos", failures)
		var panels := get_nodes_in_group("signal_panel")
		panels.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))

		# Hito 5.6 Task 4: ranura de venta en la terminal (marcador SignalPanel3).
		var sell_dock: Node = main.get("terminal_sell_dock") as Node
		_check(sell_dock != null, "la terminal tiene ranura de venta", failures)
		if sell_dock != null:
			_check(sell_dock.get_parent() == panels[2],
				"la ranura de venta cuelga del marcador SignalPanel3", failures)
			_check((panels[2] as Node3D).get_node_or_null("SignalPanelInteract") != null,
				"la ranura convive con SignalPanelInteract", failures)

			# Un disco nuevo, sin vender y con valor (id aún no exportado).
			var for_sale := signals.select_by_id(&"distant_choir")
			signals.set_azimuth(for_sale.azimuth)
			signals.set_elevation(for_sale.elevation)
			_check(bool(signals.scan().get("found", false)), "el ping halla la portadora a vender", failures)
			_align_signal(signals, for_sale)
			_check(signals.start_download(), "la descarga del disco a vender arranca", failures)
			signals.tick(8.0)
			var sell_copy := signals.download_count() - 1
			_check(signals.save_copy(sell_copy), "la copia a vender se guarda", failures)
			_check(signals.process_copy(sell_copy, 1), "la copia a vender se procesa", failures)
			var exported: Dictionary = signals.export_copy(sell_copy)
			var sell_index := signals.disks.size() - 1
			var sell_value := int(exported.get("value", 0))
			_check(sell_value > 0, "el disco a vender tiene valor", failures)

			var sale_scene := load("res://scenes/items/disk_media.tscn") as PackedScene
			var sale_media: Node = sale_scene.instantiate()
			main.add_child(sale_media)
			sale_media.global_position = Vector3(40.0, 8.0, 40.0)
			sale_media.call("setup", signals, sell_index)
			await process_frame
			var sale_inserts: Array[int] = []
			var sale_ejects: Array[int] = []
			sell_dock.connect("disk_inserted", func(_d: Node) -> void: sale_inserts.append(1))
			sell_dock.connect("disk_ejected", func(_d: Node) -> void: sale_ejects.append(1))

			var credits_before_sale := signals.credits
			player.grab(sale_media)
			_check(player.held == sale_media, "el jugador sostiene el disco para vender", failures)
			sell_dock.call("activate")
			_check(sale_inserts.size() == 1, "activar la ranura inserta el disco sostenido", failures)
			_check(player.held == null, "el disco deja de estar sostenido", failures)
			_check(bool(signals.disks[sell_index].get("sold", false)),
				"el disco insertado queda vendido", failures)
			_check(signals.credits == credits_before_sale + sell_value,
				"vender en la terminal paga créditos", failures)
			_check(sale_ejects.size() == 1 and sell_dock.get("disk") == null,
				"la terminal expulsa el disco tras vender", failures)
			var sale_interact := sale_media.get("interactable") as Interactable
			_check(not sale_media.freeze and sale_media.visible and sale_interact != null
					and sale_interact.enabled and sale_interact.collision_layer != 0,
				"expulsar devuelve el disco al mundo", failures)

			# Reinsertar un disco ya vendido no vuelve a pagar.
			var credits_after_sale := signals.credits
			player.grab(sale_media)
			sell_dock.call("activate")
			_check(sale_inserts.size() == 2 and sale_ejects.size() == 2,
				"el disco vendido se inserta y se expulsa de nuevo", failures)
			_check(signals.credits == credits_after_sale,
				"un disco ya vendido no aumenta créditos", failures)
			sale_media.queue_free()

		# Fase A de la estación física: Descargas con perillas, detector y palanca.
		var downloads := (panels[1] as Node3D).get_node_or_null("DownloadsPanel") as DownloadsPanel
		_check(downloads != null, "panel de Descargas físico", failures)
		if downloads != null:
			var console_occluder: CollisionShape3D = null
			_check(downloads.knob_count() == 1, "una sola perilla de frecuencia", failures)
			_check(downloads.get_polarity_switch() != null,
				"selector de polaridad de tres posiciones", failures)
			_check(downloads.get_detector() != null and downloads.get_save_button() != null,
				"detector y pulsador de guardado", failures)
			_check(downloads.screen_title() != "", "la pantalla de Descargas da lectura", failures)
			_check(downloads.get_node_or_null("Chassis") != null
				and downloads.get_node_or_null("Chassis/ChassisBatch0") != null,
				"la consola tiene chasis con geometría fusionada", failures)
			_check(downloads.get_node_or_null("Head") != null
				and downloads.get_node_or_null("Head/VuNeedle") != null,
				"la consola tiene cabezal y vúmetro", failures)
			_check(downloads.find_child("CrtScreen", true, false) != null
				and downloads.get_node_or_null("Lamp") != null,
				"la consola tiene CRT y lámpara", failures)
			# Encaje del mueble: cubierta, zócalo y cabezal comparten aristas.
			_check(downloads.deck_front_edge().distance_to(
				Vector3(0.0, DownloadsPanel.CABINET_TOP, DownloadsPanel.DECK_FRONT_Z)) < 0.02,
				"la cubierta muere en la arista frontal del chasis", failures)
			_check(absf(downloads.deck_back_edge().y - DownloadsPanel.RISER_TOP) < 0.01
				and absf(downloads.deck_back_edge().z - downloads.head_front_bottom().z) < 0.01,
				"la cubierta arranca en el zócalo del cabezal", failures)
			_check(absf(downloads.head_front_bottom().y - DownloadsPanel.RISER_TOP) < 0.02,
				"el cabezal se apoya en el zócalo", failures)
			var knob := downloads.get_knob(0)
			_check(knob != null, "la perilla de frecuencia existe", failures)
			if knob != null:
				var deck := downloads.get_node("Deck") as Node3D
				var seat := deck.global_transform.affine_inverse() * knob.global_position
				_check(absf(seat.y) < 0.006 and seat.z > 0.02 and seat.z < 0.33,
					"la perilla se apoya en la cubierta", failures)
				signals.select_by_id(&"relay_hum")
				_stand_and_aim(player, knob, 1.1, 6.05)
				console_occluder = _disable_focus_occluder(player, knob, [base_collision])
				for i in 4:
					await physics_frame
				_check(player.current_interactable == knob,
					"el raycast enfoca una perilla", failures)
				var frequency_before := signals.frequency
				var wheel := InputEventMouseButton.new()
				wheel.button_index = MOUSE_BUTTON_WHEEL_UP
				wheel.pressed = true
				knob._unhandled_input(wheel)
				_check(signals.frequency != frequency_before,
					"la rueda gira la perilla", failures)
				_align_signal(signals, signals.selected_def)
				downloads.sync_knobs()
				_check(signals.alignment() >= 0.99, "la perilla y el selector alinean la señal", failures)
				var lever := downloads.get_lever()
				_check(lever != null, "la palanca de descarga existe", failures)
				if lever != null:
					var detector := downloads.get_detector()
					detector.set_on(false)
					lever.activate()
					_check(not signals.is_downloading(),
						"sin detector no arranca la descarga", failures)
					detector.set_on(true)
					lever.activate()
					_check(signals.is_downloading(), "la palanca inicia la descarga", failures)
					lever.activate()
					_check(not signals.is_downloading(), "la palanca detiene la descarga", failures)

			# El pulsador guarda la copia recién descargada en la base de datos.
			signals.select_by_id(&"relay_hum")
			_align_signal(signals, signals.selected_def)
			signals.start_download()
			signals.tick(8.0)
			var saved_before := signals.saved_count()
			downloads.get_save_button().activate()
			_check(signals.saved_count() == saved_before + 1,
				"el pulsador guarda la copia en la base", failures)

			# Hito 5.6: mandos reales compartidos, arrastre angular del dial.
			var dial := downloads.get_knob(0)
			_stand_and_aim(player, dial, 1.1, 6.05)
			for i in 4:
				await physics_frame
			_check(player.current_interactable == dial,
				"el raycast enfoca el dial antes de agarrarlo", failures)
			dial.activate()
			_check(dial.get("grabbed") == true
					and Input.get_mouse_mode() == Input.MOUSE_MODE_VISIBLE,
				"E captura el dial y suelta el ratón", failures)

			var dial_center := Vector2.ZERO
			var dial_camera := dial.get_viewport().get_camera_3d()
			if dial_camera != null:
				dial_center = dial_camera.unproject_position(dial.global_position)
			var value_before_drag := dial.value
			var motion_left := InputEventMouseMotion.new()
			motion_left.position = dial_center + Vector2(-120.0, 0.0)
			motion_left.relative = Vector2(120.0, 0.0)
			var motion_right := InputEventMouseMotion.new()
			motion_right.position = dial_center + Vector2(120.0, 0.0)
			motion_right.relative = Vector2(120.0, 0.0)
			dial.call("_unhandled_input", motion_right)
			dial.call("_unhandled_input", motion_left)
			_check(absf(dial.value - value_before_drag) > 0.25,
				"el arrastre angular mueve el dial", failures)

			var yaw_before_drag := player.rotation.y
			player._unhandled_input(motion_left)
			_check(is_equal_approx(player.rotation.y, yaw_before_drag)
					and player.has_method("_mouse_look_blocked")
					and player.call("_mouse_look_blocked") == true,
				"arrastrar el dial no gira la cámara", failures)

			var release_ok := dial.has_method("release")
			if release_ok:
				dial.call("release")
			_check(release_ok and dial.get("grabbed") != true,
				"release() suelta el dial", failures)

			# Fix round 1: el arrastre no salta al cruzar el eje -X.
			dial.sync_value(500.0)
			dial.activate()
			var wrap_up := InputEventMouseMotion.new()
			wrap_up.position = dial_center + Vector2(-120.0, 10.0)
			var wrap_down := InputEventMouseMotion.new()
			wrap_down.position = dial_center + Vector2(-120.0, -10.0)
			dial.call("_unhandled_input", wrap_up)
			dial.call("_unhandled_input", wrap_down)
			_check(absf(dial.value - 500.0) < 100.0,
				"el arrastre no salta al cruzar el eje -X", failures)
			dial.call("release")

			# Fix round 1: un clic no recaptura el ratón mientras se arrastra.
			dial.activate()
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = true
			player._unhandled_input(click)
			_check(player.has_method("_can_recapture_mouse")
					and player.call("_can_recapture_mouse") == false,
				"un clic no recaptura el ratón con el dial agarrado", failures)
			dial.call("release")
			_check(player.has_method("_can_recapture_mouse")
					and player.call("_can_recapture_mouse") == true,
				"sin dial agarrado un clic sí puede recapturar", failures)

			# Fix final: Esc con dial agarrado suelta y deja el ratón listo para recapturar.
			# En headless el modo de ratón no es observable: se usa el predicado del jugador.
			dial.activate()
			var cancel := InputEventAction.new()
			cancel.action = "ui_cancel"
			cancel.pressed = true
			player._unhandled_input(cancel)
			_check(dial.get("grabbed") != true
					and player.has_method("_can_recapture_mouse")
					and player.call("_can_recapture_mouse") == true,
				"Esc con dial agarrado suelta y recaptura", failures)
			if console_occluder != null:
				console_occluder.disabled = false

		# Fase B de la estación física: Coordenadas con perillas y pulsador de ping.
		var coordinates := (panels[0] as Node3D).get_node_or_null("CoordinatesPanel") as CoordinatesPanel
		_check(coordinates != null, "panel de Coordenadas físico", failures)
		_check(panels[0].get_node_or_null("SignalPanelInteract") == null,
			"el panel físico no abre el terminal", failures)
		if coordinates != null:
			_check(coordinates.get_azimuth_knob() != null
					and coordinates.get_elevation_knob() != null
					and coordinates.get_ping_button() != null,
				"el panel tiene perillas y pulsador de ping", failures)
			_check(coordinates.find_child("CrtScreen", true, false) != null,
				"el panel tiene CRT", failures)
			var az := coordinates.get_azimuth_knob()
			var el := coordinates.get_elevation_knob()
			var ping := coordinates.get_ping_button()
			if az != null and el != null and ping != null:
				signals.select_by_id(&"relay_hum")
				signals.set_azimuth(relay.azimuth)
				signals.set_elevation(relay.elevation)
				coordinates.sync_knobs()
				_stand_and_aim(player, ping, 1.3, 6.05)
				var ping_body := panels[0].get_node_or_null("CoordinatesPanel/Collision") as Node3D
				var ping_occluder := _disable_focus_occluder(player, ping, [ping_body])
				for i in 4:
					await physics_frame
				_check(player.current_interactable == ping,
					"el raycast enfoca el pulsador de ping", failures)
				Input.action_press("interact")
				await physics_frame
				Input.action_release("interact")
				await physics_frame
				_check(signals.selected_def == relay,
					"el ping fija portadora con azimut y elevación alineados", failures)
				if ping_occluder != null:
					ping_occluder.disabled = false
		_check(power.is_circuit_powered(PowerSystem.Circuit.CALCULATIONS),
			"la estación no altera la energía", failures)

		# Fase D: Procesado ya es una máquina física en el marcador 4.
		var processing_physical := (panels[3] as Node3D).get_node_or_null("ProcessingPanel") as ProcessingPanel
		_check(processing_physical != null, "panel de Procesado físico", failures)
		_check(panels[3].get_node_or_null("SignalPanelInteract") == null,
			"sin overlay en Procesado", failures)
		console.open_tab(0)
		_check(console.current_tab() == 0,
			"la terminal sigue abriendo Reproducción", failures)
		console.close()

		# Fase D: contrato del modelo exportado desde Blender.
		var processing_model := load("res://assets/models/signal-processing-console.glb") as PackedScene
		_check(processing_model != null, "modelo de Procesado importado", failures)
		if processing_model != null:
			var processing_model_inst := processing_model.instantiate()
			_check(processing_model_inst.find_child("SIG_dial_freq", true, false) != null,
				"rueda central exportada", failures)
			_check(processing_model_inst.find_child("SIG_slot_housing", true, false) != null,
				"ranura exportada", failures)
			_check(processing_model_inst.find_child("SIG_crt_screen", true, false) == null,
				"sin CRT literal en el GLB", failures)
			processing_model_inst.free()

		# Fase D: lógica pura de decodificación, aislada del estado de la partida.
		var decode_system := SignalSystem.new()
		decode_system.setup(SignalSystem.load_catalog("res://data/signals/catalog.json"))
		decode_system.configure_balance(load("res://data/balance.tres") as GameBalance)
		_check(is_equal_approx(decode_system.decode_ready_stability, 0.78),
			"umbral de estabilidad desde balance", failures)
		_check(decode_system.decode_stability() == 0.0,
			"sin portadora no hay estabilidad", failures)
		var decode_def := decode_system.select_by_id(&"relay_hum")
		_check(decode_def != null and is_equal_approx(decode_def.decode_target, 0.5),
			"objetivo de fase en el catálogo", failures)
		if decode_def != null:
			decode_system.set_decode_tuning(0.5)
			_check(decode_system.decode_stability() == 0.0,
				"sin copia guardada la onda no se estabiliza", failures)
			decode_system.set_decode_tuning(0.0)
			_check(decode_system.decode_stability() == 0.0,
				"fase lejana da estabilidad 0", failures)
			_check(decode_system.last_saved_index() == -1,
				"sin copias no hay índice guardado", failures)
			_check(not decode_system.confirm_decode(),
				"sin copia guardada no se procesa", failures)
			_align_signal(decode_system, decode_def)
			_check(decode_system.start_download(), "la copia de prueba se descarga", failures)
			decode_system.tick(8.0)
			_check(decode_system.save_copy(0), "la copia de prueba se guarda", failures)
			_check(decode_system.last_saved_index() == 0,
				"la última copia guardada es la que se procesa", failures)
			decode_system.set_decode_tuning(0.5)
			_check(decode_system.confirm_decode(), "con fase y calidad se procesa", failures)
			_check(decode_system.copy_level(0) == 1,
				"confirmar ejecuta el nivel siguiente", failures)
			decode_system.downloads[0]["quality"] = 0.1
			_check(not decode_system.confirm_decode(),
				"calidad insuficiente bloquea el nivel siguiente", failures)
			_check(decode_system.copy_level(0) == 1,
				"el nivel no sube cuando falla la calidad", failures)

			# Fase D: panel físico con perilla, pulsador y CRT vivo.
			decode_system.downloads[0]["quality"] = 0.9
			var panel_root := Node3D.new()
			root.add_child(panel_root)
			var processing := ProcessingPanel.new()
			panel_root.add_child(processing)
			processing.setup(decode_system)

			# Hito 5.6: la máquina sólo opera sobre el disco insertado en su bandeja.
			var processing_dock: Node = processing.get("disk_dock") as Node
			_check(processing_dock != null, "Procesado tiene bandeja de disco", failures)
			_check(_call_string(processing, "status_text").contains("DISCO"),
				"sin disco el estado avisa de DISCO", failures)
			processing.get_confirm_button().activate()
			_check(not processing.is_locked(), "sin disco confirmar no bloquea", failures)
			var inserted_media: Node = null
			if processing_dock != null:
				var exported: Dictionary = decode_system.export_copy(0)
				_check(not exported.is_empty(), "la copia se exporta a disco para procesarla", failures)
				var media_scene := load("res://scenes/items/disk_media.tscn") as PackedScene
				inserted_media = media_scene.instantiate()
				panel_root.add_child(inserted_media)
				inserted_media.call("setup", decode_system, decode_system.disk_count() - 1)
				await process_frame
				processing_dock.call("insert", inserted_media)
				_check(processing_dock.get("disk") == inserted_media,
					"el disco queda insertado en la bandeja del panel", failures)

			_check(processing.get_decode_knob() != null
					and not processing.get_decode_knob().visible,
				"perilla de fase invisible sobre el modelo", failures)
			_check(processing.get_confirm_button() != null
					and not processing.get_confirm_button().visible,
				"pulsador de confirmar invisible sobre el modelo", failures)
			_check(processing.get_crt() != null, "el panel tiene CRT vivo", failures)
			_check(not processing.is_locked(), "el panel arranca sin bloqueo", failures)
			var phase_knob := processing.get_decode_knob()
			phase_knob.sync_value(0.5)
			await process_frame
			await process_frame
			_check(is_equal_approx(decode_system.decode_tuning, 0.5),
				"girar la perilla cambia la fase en el mismo frame", failures)
			_check(is_equal_approx(processing.get_crt().stability, 1.0),
				"la onda del CRT se estabiliza al girar la perilla", failures)
			processing.get_confirm_button().activate()
			_check(processing.is_locked(), "confirmar enciende el LED LOCK", failures)
			_check(_call_float(processing, "progress") > 0.0,
				"el progreso del disco avanza al procesar", failures)
			if inserted_media != null:
				var plate: Label3D = inserted_media.get("label") as Label3D
				_check(plate != null and plate.text.contains("NIVEL 2"),
					"la placa del disco refleja el nivel procesado", failures)
			processing.get_confirm_button().activate()
			_check(decode_system.copy_level(0) == 3,
				"el panel permite procesar los tres niveles", failures)

			# Retirar el disco devuelve el panel al estado sin disco.
			if processing_dock != null:
				processing_dock.call("eject")
			_check(is_equal_approx(_call_float(processing, "progress"), 0.0)
					and _call_string(processing, "status_text").contains("DISCO")
					and not processing.is_locked(),
				"retirar el disco devuelve el panel a sin disco", failures)
			processing.get_confirm_button().activate()
			_check(not processing.is_locked()
					and _call_string(processing, "status_text").contains("DISCO"),
				"confirmar sin disco falla con motivo DISCO", failures)

			# La bandeja inserta el disco sostenido: al cogerlo se pierde el foco.
			if processing_dock != null and inserted_media != null:
				player.grab(inserted_media)
				_check(player.held == inserted_media, "el jugador sostiene el disco", failures)
				processing_dock.call("activate")
				_check(processing_dock.get("disk") == inserted_media and player.held == null,
					"activar la bandeja inserta el disco sostenido", failures)
				processing_dock.call("eject")
				inserted_media.queue_free()

		# Fase D: la fase objetivo pertenece a la copia que se va a procesar.
		var mismatch_system := SignalSystem.new()
		mismatch_system.setup(SignalSystem.load_catalog("res://data/signals/catalog.json"))
		mismatch_system.configure_balance(load("res://data/balance.tres") as GameBalance)
		var saved_def := mismatch_system.select_by_id(&"distant_choir")
		_align_signal(mismatch_system, saved_def)
		mismatch_system.start_download()
		mismatch_system.tick(8.0)
		mismatch_system.save_copy(0)
		var other_def := mismatch_system.select_by_id(&"relay_hum")
		mismatch_system.set_decode_tuning(other_def.decode_target)
		_check(mismatch_system.decode_stability() < mismatch_system.decode_ready_stability,
			"la fase objetivo sigue a la copia guardada, no al escaneo actual", failures)
		_check(not mismatch_system.confirm_decode(),
			"no se procesa una copia ajena a la fase sintonizada", failures)
		_check(mismatch_system.copy_level(0) == 0, "la copia ajena no sube de nivel", failures)

		var no_copy_system := SignalSystem.new()
		no_copy_system.setup(SignalSystem.load_catalog("res://data/signals/catalog.json"))
		no_copy_system.configure_balance(load("res://data/balance.tres") as GameBalance)
		no_copy_system.select_by_id(&"relay_hum")
		no_copy_system.set_decode_tuning(0.5)
		_check(not no_copy_system.confirm_decode(), "sin copia no se confirma", failures)
		_check(no_copy_system.status().contains("COPIA"),
			"sin copia explica el motivo", failures)

		var gate_system := SignalSystem.new()
		gate_system.setup(SignalSystem.load_catalog("res://data/signals/catalog.json"))
		gate_system.configure_balance(load("res://data/balance.tres") as GameBalance)
		var gate_def := gate_system.select_by_id(&"relay_hum")
		_align_signal(gate_system, gate_def)
		gate_system.start_download()
		gate_system.tick(8.0)
		gate_system.save_copy(0)
		_check(gate_system.export_copy(0).is_empty(),
			"sin procesar no se exporta a disco", failures)
		_check(gate_system.status().contains("PROCESA"),
			"exportar sin procesar explica el motivo", failures)

	# Hito 6: ciclo diario, tarea, tienda y dron.
	_check(cycle != null, "DailyCycle presente", failures)
	_check(cycle_console != null, "terminal del ciclo presente", failures)
	if cycle != null and cycle_console != null:
		_check(is_equal_approx(cycle.clock.minutes_per_second, 0.32),
			"un día dura 75 min reales", failures)
		_check(cycle.clock.day == 1 and cycle.clock.hour() >= 18,
			"el día arranca a las 18:00", failures)
		_check(cycle.task != null and cycle.task.day == 1, "la tarea del día 1 existe", failures)

		var task := cycle.task
		_check(cycle.qualifying_signals() >= task.signals_required,
			"hay señales que cumplen la tarea", failures)
		var credits_before := signals.credits
		var points_before := cycle.economy.points
		_check(cycle.deliver_task(), "la tarea se entrega", failures)
		_check(signals.credits == credits_before + task.reward_credits,
			"la tarea paga créditos", failures)
		_check(cycle.economy.points == points_before + task.reward_points,
			"la tarea paga puntos", failures)
		_check(not cycle.deliver_task(), "no se entrega dos veces", failures)

		# Tienda: rechazo sin créditos, cobro y pedido pendiente.
		var poor := cycle.economy.buy("empty_disk", 0)
		_check(not bool(poor.get("ok", true)), "la tienda rechaza sin créditos", failures)
		var credits_store := signals.credits
		var purchase := cycle.buy("empty_disk")
		_check(bool(purchase.get("ok", false)) and signals.credits == credits_store - 25,
			"la tienda cobra el pedido", failures)
		_check(cycle.economy.pending_orders() == 1, "el pedido espera al dron", failures)

		# Dormir cruza medianoche y el dron entrega a las 06:00.
		cycle.clock.sleep_to(6)
		_check(cycle.clock.hour() == 6 and cycle.clock.day == 2,
			"dormir avanza a las 06:00 del día siguiente", failures)
		_check(cycle.economy.pending_orders() == 0, "el dron entrega el pedido", failures)
		_check(cycle.last_gifts.size() >= 2, "el dron trae el pedido y un disco vacío", failures)
		_check(cycle.task != null and cycle.task.day == 2, "la tarea se renueva a medianoche", failures)
		_check(player.inventory.items.size() >= 2, "el dron deja los bultos en la mochila", failures)

		# No entregar la tarea del día 2 aplica multa.
		var points_fine := cycle.economy.points
		cycle.clock.sleep_to(6)
		_check(cycle.economy.points < points_fine, "no entregar aplica multa", failures)

		# Bonus semanal: paga una vez y no se repite.
		var points_bonus := cycle.economy.points
		var bonus := cycle.economy.weekly_bonus(1)
		_check(bonus == 100 and cycle.economy.points == points_bonus + 100,
			"el bonus semanal paga puntos", failures)
		_check(cycle.economy.weekly_bonus(1) == 0, "el bonus no se cobra dos veces", failures)

		# Guardado provisional en memoria.
		var snap := cycle.snapshot()
		var saved_day := cycle.clock.day
		cycle.clock.day = 9
		cycle.restore(snap)
		_check(cycle.clock.day == saved_day, "el guardado provisional restaura el día", failures)
		_check(cycle.task != null and cycle.task.day == saved_day,
			"el guardado provisional restaura la tarea", failures)

		# HUD y terminal.
		hud._refresh_clock()
		_check(hud.clock_label is Label and hud.clock_label.text.contains("DÍA"),
			"el HUD muestra el reloj", failures)
		_check(cycle_console.tab_count() == 4, "la terminal tiene cuatro pestañas", failures)
		cycle_console.open_tab(1)
		_check(cycle_console.is_open() and cycle_console.current_tab() == 1,
			"la terminal abre Tarea", failures)
		cycle_console.close()
		_check(not cycle_console.is_open(), "la terminal se cierra", failures)

		var terminal := base.get_node_or_null("MainComputer") as Interactable
		_check(terminal != null, "la terminal física existe", failures)
		if terminal != null:
			_stand_and_aim(player, terminal, 1.3, 6.05)
			for i in 4:
				await physics_frame
			_check(player.current_interactable == terminal,
				"el raycast enfoca la terminal", failures)
			Input.action_press("interact")
			await physics_frame
			Input.action_release("interact")
			await physics_frame
			_check(cycle_console.is_open(), "E abre la terminal", failures)
			cycle_console.close()

	await _test_terrain_road(failures)
	_check(await _test_snowcat(failures) == true,
		"las pruebas del Snowcat terminan sin errores de ejecución", failures)
	_finish(failures)


func _test_terrain_road(failures: Array[String]) -> void:
	# Llamada dinámica para que el test RED falle por ausencia del método, no por parse error.
	var tm := TerrainMap.new()
	var road_pts: Array = tm.call(&"road_points") if tm.has_method(&"road_points") else []
	_check(road_pts.size() == 9, "pista del Snowcat definida por 9 puntos", failures)
	var last_pt: Vector2 = road_pts[8] if road_pts.size() == 9 else Vector2.ZERO
	_check(last_pt == TerrainMap.GATE_POS, "la pista termina en GATE", failures)

	var gate := TerrainMap.GATE_POS
	_check(TerrainMap.road_factor(gate.x, gate.y) >= 0.99, "GATE dentro de la calzada", failures)
	# Punto interior del primer tramo (10.5,-33) -> (13,-64), con su perpendicular.
	var axis := Vector2(11.75, -48.5)
	var perp := Vector2(0.9968, 0.0803)
	var near_pt := axis + perp * 3.0
	var far_pt := axis + perp * 4.8
	_check(TerrainMap.road_factor(near_pt.x, near_pt.y) >= 0.99,
		"a 3 m del eje sigue dentro de la calzada", failures)
	_check(TerrainMap.road_factor(far_pt.x, far_pt.y) <= 0.1,
		"a 4,8 m del eje ya está fuera de la calzada", failures)

	var max_jump := 0.0
	if road_pts.size() == 9:
		for i in range(road_pts.size() - 1):
			var a: Vector2 = road_pts[i]
			var b: Vector2 = road_pts[i + 1]
			var steps := maxi(1, int(ceil(a.distance_to(b) / 2.0)))
			var prev_y := TerrainMap.height_at(a.x, a.y)
			for s in range(1, steps + 1):
				var q: Vector2 = a.lerp(b, float(s) / float(steps))
				var y := TerrainMap.height_at(q.x, q.y)
				max_jump = maxf(max_jump, absf(y - prev_y))
				prev_y = y
	_check(max_jump < 1.5, "pista sin saltos de altura cada 2 m (max %.2f m)" % max_jump, failures)

	var ring_y := -9999.0
	if tm.has_method(&"height_for_ring"):
		ring_y = float(tm.call(&"height_for_ring", 480.0, -300.0, 48.0, 480.0))
	_check(absf(ring_y - TerrainMap.height_at(480.0, -300.0)) < 1.0,
		"costura del anillo Outer sin salto de altura", failures)

	var arena := SubViewport.new()
	arena.own_world_3d = true
	root.add_child(arena)
	var terrain := TerrainBuilder.new() as TerrainBuilder
	arena.add_child(terrain)
	await process_frame
	var ribbon := terrain.get_node_or_null("RoadRibbon") as StaticBody3D
	var shape_node := ribbon.get_node_or_null("RoadRibbonShape") as CollisionShape3D if ribbon != null else null
	var concave := shape_node.shape as ConcavePolygonShape3D if shape_node != null else null
	_check(ribbon != null, "TerrainBuilder crea el nodo RoadRibbon", failures)
	_check(concave != null and not concave.get_faces().is_empty(),
		"RoadRibbon con colisión ConcavePolygonShape3D no vacía", failures)
	_check(ribbon != null and ribbon.collision_layer == 1,
		"RoadRibbon en la capa física 1", failures)

	var mesh_inst := ribbon.get_node_or_null("RoadRibbonMesh") as MeshInstance3D if ribbon != null else null
	var mesh_arrays: Array = []
	if mesh_inst != null and mesh_inst.mesh != null and mesh_inst.mesh.get_surface_count() > 0:
		mesh_arrays = mesh_inst.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = mesh_arrays[Mesh.ARRAY_VERTEX] if not mesh_arrays.is_empty() else PackedVector3Array()
	var min_lift := INF if not verts.is_empty() else -1.0
	for v in verts:
		min_lift = minf(min_lift, v.y - TerrainMap.height_at(v.x, v.z))
	_check(min_lift >= 0.02,
		"malla visual de la cinta al menos 0,02 m sobre el terreno (min %.3f m)" % min_lift, failures)
	var col_faces: PackedVector3Array = concave.get_faces() if concave != null else PackedVector3Array()
	var max_col_error := 0.0
	for v in col_faces:
		max_col_error = maxf(max_col_error, absf(v.y - TerrainMap.height_at(v.x, v.z)))
	_check(max_col_error < 0.001,
		"colisión de la cinta en la altura original (max %.4f m)" % max_col_error, failures)
	arena.queue_free()


func _min_eye_clearance(vehicle: Snowcat) -> float:
	var eye := vehicle.find_child("DriverEye", true, false) as Node3D
	if eye == null:
		return INF
	var nearest := INF
	for child in vehicle.model_root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		var mesh := instance.mesh
		if mesh == null:
			continue
		var glass := false
		for surface in mesh.get_surface_count():
			var material := instance.get_active_material(surface)
			if material != null and material.resource_name.contains("Glass"):
				glass = true
		if glass:
			continue
		for vertex in mesh.get_faces():
			nearest = minf(nearest, eye.global_position.distance_to(instance.global_transform * vertex))
	return nearest


func _check_model_shape(vehicle: Snowcat, failures: Array[String]) -> void:
	var model := vehicle.model_root.get_child(0) as Node3D if vehicle.model_root.get_child_count() > 0 else null
	_check(model != null, "Snowcat instancia la raíz del GLB para medirla", failures)
	if model == null:
		return
	var bounds := AABB()
	var first := true
	var tris := 0
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		var mesh := instance.mesh
		if mesh == null:
			continue
		var local := vehicle.global_transform.affine_inverse() * instance.global_transform * mesh.get_aabb()
		bounds = local if first else bounds.merge(local)
		first = false
		tris += mesh.get_faces().size() / 3
	var size := bounds.size if not first else Vector3.ZERO
	_check(absf(size.x - 2.4) < 0.25, "el GLB mide 2,4 m de ancho (medido %.2f)" % size.x, failures)
	_check(absf(size.y - 2.5) < 0.25, "el GLB mide 2,5 m de alto (medido %.2f)" % size.y, failures)
	_check(absf(size.z - 4.2) < 0.35, "el GLB mide 4,2 m de largo (medido %.2f)" % size.z, failures)
	_check(tris >= 8000 and tris <= 14000, "el GLB tiene entre 8.000 y 14.000 tris (medidos %d)" % tris, failures)
	_check(_min_eye_clearance(vehicle) >= 0.30, "DriverEye con >=0,30 m de despeje", failures)
	_check(model.find_child("DriverEye", true, false) != null,
		"el GLB incluye el marcador DriverEye", failures)
	var required_nodes: Array[String] = [
		"Track_L", "Track_R",
		"Wheel_L_01", "Wheel_L_02", "Wheel_L_03", "Wheel_L_04", "Wheel_L_05",
		"Wheel_R_01", "Wheel_R_02", "Wheel_R_03", "Wheel_R_04", "Wheel_R_05",
		"Door_L", "Door_R", "Plow_Blade", "Cargo_Bed", "Beacon", "Headlight_L", "Headlight_R",
	]
	for node_name in required_nodes:
		_check(model.find_child(node_name, true, false) != null,
			"el GLB incluye el nodo " + node_name, failures)


func _test_snowcat(failures: Array[String]) -> bool:
	_release_actions()
	var arena := SubViewport.new()
	arena.own_world_3d = true
	root.add_child(arena)
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(400.0, 1.0, 400.0)
	floor_shape.shape = floor_box
	floor_body.position.y = -0.5
	floor_body.add_child(floor_shape)
	arena.add_child(floor_body)
	var vehicle := (load("res://scenes/vehicles/snowcat.tscn") as PackedScene).instantiate() as Snowcat
	vehicle.position = Vector3(0.0, 0.5, 0.0)
	arena.add_child(vehicle)
	var operator := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as Player
	operator.position = Vector3(-4.0, 0.1, 0.0)
	arena.add_child(operator)
	await process_frame
	var model := vehicle.model_root.get_child(0) as Node3D if vehicle.model_root.get_child_count() > 0 else null
	_check(model != null and model.scene_file_path == Snowcat.MODEL_PATH and not vehicle.fallback.visible,
		"Snowcat carga snowcat.glb y oculta el fallback", failures)
	_check_model_shape(vehicle, failures)
	var track_l := model.find_child("Track_L", true, false) as MeshInstance3D if model != null else null
	var track_material := track_l.get_active_material(0) as StandardMaterial3D if track_l != null else null
	_check(track_material != null, "Track_L del GLB expone su material real", failures)
	var uv_start: float = track_material.uv1_offset.x if track_material != null else 0.0
	var visible_budget := _count_budget(vehicle)
	vehicle.fallback.visible = true
	var fallback_budget := _count_budget(vehicle)
	vehicle.fallback.visible = false
	_check(int(visible_budget["triangles"]) > 0
		and int(fallback_budget["triangles"]) > int(visible_budget["triangles"]),
		"el presupuesto cuenta el GLB visible sin duplicar el fallback oculto", failures)
	var budget: Dictionary = _count_budget(model) if model != null else {}
	_check(int(budget.get("triangles", 0)) < 20000
			and int(budget.get("draws", 0)) <= 6,
		"presupuesto del Snowcat: <20k tris y <=6 draws (%d tris, %d draws)" % [
			int(budget.get("triangles", 0)), int(budget.get("draws", 0))], failures)
	var bus_idx := AudioServer.get_bus_index(&"Snowcat")
	_check(bus_idx >= 0, "existe el bus de audio Snowcat", failures)
	if bus_idx >= 0:
		_check(is_equal_approx(AudioServer.get_bus_volume_db(bus_idx), -18.0),
			"el bus Snowcat queda a -18 dB", failures)
		_check(AudioServer.get_bus_effect_count(bus_idx) >= 1
			and AudioServer.get_bus_effect(bus_idx, 0) is AudioEffectLimiter,
			"el bus Snowcat lleva limitador", failures)
	var audio := vehicle.get_node_or_null("SnowcatAudio") as SnowcatAudio
	_check(audio != null, "Snowcat tiene audio procedural", failures)
	if audio != null:
		var stream := audio.get_node_or_null("SnowcatStream") as AudioStreamPlayer3D
		_check(stream != null and stream.playing and stream.stream is AudioStreamGenerator,
			"el generador procedural del Snowcat está reproduciendo", failures)
		if stream != null:
			_check(stream.bus == &"Snowcat", "el player del Snowcat usa el bus Snowcat", failures)
			_check(is_equal_approx(stream.max_db, 0.0), "max_db del player a 0", failures)
			_check(is_equal_approx(stream.unit_size, 5.0), "unit_size del player a 5 m", failures)
			_check(audio.volume_db <= -6.0, "el player del Snowcat queda a -6 dB o menos", failures)
			_check(audio.has_method("trigger_event"), "SnowcatAudio expone trigger_event", failures)
			if audio.has_method("trigger_event"):
				audio.call("trigger_event", "start", 1.0)
				await process_frame
				_check(str(audio.get("_last_event")) == "start",
					"trigger_event guarda el tipo de evento", failures)
				_check(float(audio.get("_event_gain")) > 0.0,
					"trigger_event arma la envolvente del evento", failures)
	for i in 90:
		await physics_frame
	_check(vehicle.grounded and vehicle.global_position.y > 0.3 and vehicle.global_position.y < 0.8,
		"la suspensión del Snowcat se apoya estable sobre suelo plano", failures)
	for ray: RayCast3D in vehicle.suspension.get_children():
		_check(ray.is_colliding() and ray.get_collider() == floor_body,
			"la suspensión detecta el suelo: " + ray.name, failures)
	var ray_nodes := vehicle.suspension.get_children()
	var ray_masks: Array[int] = []
	for node in ray_nodes:
		ray_masks.append((node as RayCast3D).collision_mask)
	for i in 4:
		(ray_nodes[i] as RayCast3D).collision_mask = 0
	await physics_frame
	_check(not vehicle.grounded, "grounded exige al menos 3 contactos", failures)
	for i in ray_nodes.size():
		(ray_nodes[i] as RayCast3D).collision_mask = ray_masks[i]
	await physics_frame
	_check(vehicle.grounded, "grounded se restaura con los 6 rayos", failures)
	# Task B: entrada validada por DoorPoint y línea de visión despejada.
	var door_point := vehicle.find_child("DoorPoint", true, false) as Node3D
	_check(door_point != null, "Snowcat expone el marcador DoorPoint", failures)
	if door_point != null:
		operator.global_position = door_point.global_position + Vector3(-1.4, -1.55, 0.0)
		operator.global_position.y = 0.1
		await physics_frame
		_check(bool(vehicle.call("_can_enter", operator)),
			"el operador junto a la puerta puede entrar", failures)
		var blocker := StaticBody3D.new()
		var blocker_shape := CollisionShape3D.new()
		var blocker_box := BoxShape3D.new()
		blocker_box.size = Vector3(0.4, 3.0, 1.0)
		blocker_shape.shape = blocker_box
		blocker.add_child(blocker_shape)
		arena.add_child(blocker)
		blocker.global_position = (operator.camera.global_position + door_point.global_position) * 0.5
		await physics_frame
		_check(not bool(vehicle.call("_can_enter", operator)),
			"una caja entre operador y DoorPoint bloquea la entrada", failures)
		blocker.queue_free()
		await process_frame
		_check(bool(vehicle.call("_can_enter", operator)),
			"retirar la caja restaura la entrada", failures)
	vehicle.enter(operator)
	if audio != null:
		await process_frame
		_check(str(audio.get("_last_event")) == "start",
			"entrar al Snowcat dispara el arranque", failures)
	# Task B: cámara anclada al ojo del conductor.
	# near se almacena en float32: 0.12 se lee como 0.11999999...
	_check(vehicle.cab_camera.near >= 0.119, "cámara de cabina con near >= 0,12", failures)
	var driver_eye := vehicle.find_child("DriverEye", true, false) as Node3D
	_check(driver_eye != null, "marcador DriverEye disponible", failures)
	if driver_eye != null:
		_check(vehicle.cab_camera_rig.global_position.distance_to(driver_eye.global_position) < 0.02,
			"el rig de cámara queda anclado al ojo al entrar", failures)
	var clearance := _number(vehicle, &"debug_eye_clearance", 0.0)
	_check(clearance >= 0.30, "debug_eye_clearance >= 0,30 m (%.3f)" % clearance, failures)
	_check(is_equal_approx(clearance, _min_eye_clearance(vehicle)),
		"debug_eye_clearance coincide con el despeje medido del GLB", failures)
	_check(vehicle.get_driver() == operator and vehicle.is_driving(),
		"Snowcat acepta al conductor", failures)
	_check(not operator.visible and operator.collision.disabled
		and not operator.is_physics_processing() and not operator.is_processing()
		and not operator.is_processing_input() and not operator.is_processing_unhandled_input(),
		"entrar desactiva cuerpo y procesamiento del jugador", failures)
	_check(vehicle.cab_camera.current and not operator.camera.current,
		"entrar cambia a la cámara de cabina", failures)
	var left_light := vehicle.get_node("Headlights/SpotLight_L") as SpotLight3D
	var right_light := vehicle.get_node("Headlights/SpotLight_R") as SpotLight3D
	vehicle.toggle_headlights()
	_check(not vehicle.headlights_on and not left_light.visible and not right_light.visible,
		"Snowcat apaga ambos faros", failures)
	vehicle.toggle_headlights()
	_check(vehicle.headlights_on and left_light.visible and right_light.visible,
		"Snowcat enciende ambos faros", failures)
	var blade := model.find_child("Plow_Blade", true, false) as Node3D if model != null else null
	var blade_rest := blade.position if blade != null else Vector3.ZERO
	vehicle.set_plow_raised(true)
	await process_frame
	if audio != null:
		var last_event := str(audio.get("_last_event"))
		_check(last_event == "plow" or last_event == "brake",
			"la pala dispara un evento de audio", failures)
		_check(last_event == "plow", "la pala dispara el evento plow", failures)
	await create_timer(0.45).timeout
	_check(vehicle.plow_raised and blade != null and blade.position.y > blade_rest.y + 0.6,
		"Snowcat levanta físicamente la pala", failures)
	vehicle.set_plow_raised(false)
	await create_timer(0.45).timeout
	_check(not vehicle.plow_raised and blade != null and blade.position.is_equal_approx(blade_rest),
		"Snowcat devuelve la pala al reposo", failures)
	var start := vehicle.global_position
	Input.action_press("move_forward")
	for i in 120:
		await physics_frame
	_check(_number(vehicle, &"debug_traction_calls", -1.0) == 1.0,
		"la tracción se aplica una sola vez por tick", failures)
	_check(_number(vehicle, &"debug_total_spring", 0.0) > 0.0,
		"la suspensión acumula su fuerza de resorte", failures)
	if track_material != null:
		_check(not is_equal_approx(track_material.uv1_offset.x, uv_start),
			"el material real de Track_L desplaza su UV al acelerar", failures)
	Input.action_release("move_forward")
	_check(start.z - vehicle.global_position.z > 2.0 and vehicle.linear_velocity.length() > 1.0
		and vehicle.global_position.y > 0.0 and vehicle.grounded,
		"Snowcat avanza realmente por tracción sobre suelo plano", failures)
	if audio != null:
		_check(bool(audio.get("_engine_on")) and is_equal_approx(float(audio.get("_throttle")), 1.0)
			and float(audio.get("_speed_mps")) > 1.0 and bool(audio.get("_grounded")),
			"el audio recibe conductor, acelerador, velocidad y contacto reales", failures)
	# Task C: frenos con conductor y límite suave de velocidad.
	Input.action_press("move_forward")
	for i in 90:
		await physics_frame
	Input.action_release("move_forward")
	var brake_start := vehicle.linear_velocity.length()
	_check(brake_start > 5.0, "el snowcat supera 5 m/s antes de frenar (%.2f)" % brake_start, failures)
	Input.action_press("jump")
	for i in 40:
		await physics_frame
	Input.action_release("jump")
	_check(vehicle.linear_velocity.length() < brake_start * 0.4,
		"el freno reduce la velocidad al menos un 60 %", failures)
	if audio != null:
		_check(str(audio.get("_last_event")) == "brake",
			"frenar dispara el evento brake", failures)
		_check(_number(audio, "_braking", 0.0) > 0.5,
			"el audio recibe el estado de frenado", failures)
		_check(_number(audio, "_rpm", 0.0) > 0.2,
			"el régimen del motor sigue a velocidad y acelerador", failures)
	Input.action_press("move_back")
	for i in 20:
		await physics_frame
	if audio != null:
		_check(_number(audio, "_reverse", 0.0) > 0.5
			and is_equal_approx(float(audio.get("_throttle")), 1.0),
			"el audio distingue la reversa del acelerador con signo", failures)
	Input.action_release("move_back")
	for i in 2:
		await physics_frame
	# Task B: un segundo operador no arrebata la cabina al conductor.
	var operator2 := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as Player
	arena.add_child(operator2)
	if door_point != null:
		operator2.global_position = door_point.global_position + Vector3(0.0, -1.55, 2.0)
		operator2.global_position.y = 0.1
	await process_frame
	vehicle.enter(operator2)
	_check(vehicle.get_driver() != operator2 and vehicle.get_driver() == operator,
		"un segundo operador no desplaza al conductor", failures)
	_check(not operator2.camera.current,
		"el segundo operador conserva su cámara apagada", failures)
	operator2.queue_free()
	await process_frame
	vehicle.set("_was_braking", false)
	vehicle.exit()
	_check(not vehicle.is_driving() and vehicle.get_driver() == null,
		"Snowcat libera al conductor", failures)
	if audio != null:
		_check(str(audio.get("_last_event")) == "stop",
			"salir del Snowcat dispara el apagado", failures)
		for i in 2:
			await physics_frame
		_check(str(audio.get("_last_event")) == "stop",
			"el freno no suena sin conductor tras salir", failures)
		vehicle.call("_tween_doors", true)
		_check(str(audio.get("_last_event")) == "door",
			"mover las puertas dispara el evento door", failures)
		for i in 60:
			await process_frame
			var played_wait: Variant = audio.get("_played_events")
			if played_wait is Array and (played_wait as Array).has("door") \
					and (played_wait as Array).has("start") and (played_wait as Array).has("stop"):
				break
		var played_flow: Variant = audio.get("_played_events")
		_check(played_flow is Array and (played_flow as Array).has("door")
			and (played_flow as Array).has("start") and (played_flow as Array).has("stop"),
			"entrar y salir de verdad sintetiza puerta, arranque y apagado", failures)
	_check(operator.visible and not operator.collision.disabled
		and operator.is_physics_processing() and operator.is_processing()
		and operator.is_processing_input() and operator.is_processing_unhandled_input(),
		"salir restaura cuerpo y procesamiento del jugador", failures)
	_check(operator.camera.current and not vehicle.cab_camera.current
		and operator.velocity == Vector3.ZERO and vehicle.cab_interactable.enabled,
		"salir restaura cámara, velocidad e interacción del jugador", failures)
	_check(absf(operator.global_position.y - 0.05) < 0.06,
		"salir deja al jugador sobre el suelo plano (y=%.2f)" % operator.global_position.y, failures)
	for i in 2:
		await physics_frame
	if audio != null:
		_check(not bool(audio.get("_engine_on")) and is_zero_approx(float(audio.get("_throttle"))),
			"el audio apaga el motor al salir", failures)
		_check(vehicle.has_method("_check_impacts")
			and vehicle.contact_monitor and vehicle.max_contacts_reported > 0,
			"el Snowcat comprueba impulsos de contacto", failures)
		if vehicle.has_method("_check_impacts"):
			var contact := ContactStub.new()
			contact.impulses = [Vector3(0.0, 2000.0, 0.0)]
			vehicle.call("_check_impacts", contact)
			await physics_frame
			_check(_number(audio, "_impact", 0.0) > 0.0,
				"el audio recibe la magnitud del impacto", failures)
			for i in 3:
				await physics_frame
				vehicle.call("_check_impacts", contact)
			_check(_number(vehicle, "debug_impact_count", 0.0) == 1.0,
				"un contacto sostenido dispara un solo impacto", failures)
			_check(str(audio.get("_last_event")) == "impact",
				"un impulso por encima del umbral dispara impact", failures)
			for i in 16:
				await physics_frame
			vehicle.call("_check_impacts", contact)
			_check(_number(vehicle, "debug_impact_count", 0.0) == 2.0,
				"tras el debounce un nuevo impacto vuelve a sonar", failures)
	_release_actions()
	arena.queue_free()
	await process_frame
	await _test_snowcat_slope(failures)
	await _test_snowcat_top_speed(failures)
	return true


func _seat_test_driver(vehicle: Snowcat, operator: Player) -> void:
	# Asiento directo para pruebas de física: no hay singleton ni Player global.
	operator.set_physics_process(false)
	operator.set_process(false)
	operator.set_process_input(false)
	operator.set_process_unhandled_input(false)
	operator.collision.disabled = true
	operator.visible = false
	vehicle.driver = operator
	vehicle._apply_driver_state(true)


func _test_snowcat_slope(failures: Array[String]) -> void:
	_release_actions()
	var arena := SubViewport.new()
	arena.own_world_3d = true
	root.add_child(arena)
	var slope := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80.0, 1.0, 80.0)
	shape.shape = box
	slope.add_child(shape)
	slope.position.y = -0.5
	slope.rotation.x = deg_to_rad(15.0)
	arena.add_child(slope)
	var vehicle := (load("res://scenes/vehicles/snowcat.tscn") as PackedScene).instantiate() as Snowcat
	vehicle.position = Vector3(0.0, -0.5, 4.0)
	vehicle.rotation.x = deg_to_rad(15.0)
	arena.add_child(vehicle)
	var operator := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as Player
	arena.add_child(operator)
	await process_frame
	_seat_test_driver(vehicle, operator)
	var start := vehicle.global_position
	Input.action_press("move_forward")
	var grounded_frames := 0
	var max_bounce := 0.0
	for i in 120:
		await physics_frame
		if vehicle.grounded:
			grounded_frames += 1
		max_bounce = maxf(max_bounce, absf(vehicle.linear_velocity.y))
	Input.action_release("move_forward")
	_check(vehicle.global_position.z < start.z - 1.5,
		"el snowcat avanza cuesta arriba", failures)
	_check(vehicle.global_position.y > start.y + 0.3,
		"el snowcat gana altura sobre la pendiente", failures)
	_check(grounded_frames >= 80,
		"la suspensión mantiene contacto en la pendiente (%d/120)" % grounded_frames, failures)
	_check(max_bounce < 1.5, "la pendiente no rebota (%.2f m/s)" % max_bounce, failures)
	vehicle.driver = null
	_release_actions()
	arena.queue_free()
	await process_frame


func _test_snowcat_top_speed(failures: Array[String]) -> void:
	_release_actions()
	var arena := SubViewport.new()
	arena.own_world_3d = true
	root.add_child(arena)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600.0, 1.0, 600.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	arena.add_child(floor_body)
	var vehicle := (load("res://scenes/vehicles/snowcat.tscn") as PackedScene).instantiate() as Snowcat
	vehicle.position = Vector3(0.0, 0.5, 0.0)
	arena.add_child(vehicle)
	var operator := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as Player
	arena.add_child(operator)
	await process_frame
	_seat_test_driver(vehicle, operator)
	for i in 60:
		await physics_frame
	Input.action_press("move_forward")
	var previous := 0.0
	var peak := 0.0
	var max_step := 0.0
	for i in 300:
		await physics_frame
		var speed := vehicle.linear_velocity.length()
		peak = maxf(peak, speed)
		max_step = maxf(max_step, absf(speed - previous))
		previous = speed
	Input.action_release("move_forward")
	_check(peak <= vehicle.max_speed + 1.5,
		"la velocidad no excede el límite (%.2f m/s)" % peak, failures)
	_check(max_step < 0.4,
		"el límite no recorta de golpe (%.3f m/s por frame)" % max_step, failures)
	vehicle.driver = null
	_release_actions()
	arena.queue_free()
	await process_frame


func _align_signal(system: SignalSystem, def: SignalDef) -> void:
	if def == null:
		return
	system.set_knob(&"frequency", def.frequency)
	system.set_knob(&"polarity", def.polarity)


func _measure_speed(player: Player, action: String) -> float:
	_reset_player(player, Vector3(-17.0, 4.45, -9.5))
	for i in 2:
		await physics_frame
	Input.action_press("move_right")
	if action != "":
		Input.action_press(action)
	for i in 24:
		await physics_frame
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	Input.action_release("move_right")
	if action != "":
		Input.action_release(action)
	for i in 2:
		await physics_frame
	return speed


func _reset_player(player: Player, position: Vector3) -> void:
	_release_actions()
	player.global_position = position
	player.velocity = Vector3.ZERO
	player.rotation = Vector3.ZERO
	player.head.rotation = Vector3.ZERO


func _release_actions() -> void:
	for action in ["move_forward", "move_back", "move_left", "move_right", "sprint", "crouch",
			"jump", "interact", "drop", "toggle_test_panel"]:
		Input.action_release(action)


func _disable_focus_occluder(player: Player, target: Node3D,
		bodies: Array[Node3D]) -> CollisionShape3D:
	# Los paneles prototipo están montados sobre colisiones gruesas de la base:
	# se retira solo la forma que tapa el rayo, se devuelve para restaurarla.
	var query := PhysicsRayQueryParameters3D.create(
		player.camera.global_position, target.global_position, 1)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var excluded: Array[RID] = [player.get_rid()]
	var node: Node = target
	while node != null:
		var collider := node as CollisionObject3D
		if collider != null:
			excluded.append(collider.get_rid())
		node = node.get_parent()
	query.exclude = excluded
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
	for body in bodies:
		if body == null:
			continue
		for child in body.get_children():
			var shape := child as CollisionShape3D
			if shape == null or shape.shape == null:
				continue
			var box: AABB = shape.global_transform * shape.shape.get_debug_mesh().get_aabb()
			if box.grow(0.05).has_point(hit_pos):
				shape.disabled = true
				return shape
	return null


func _stand_and_aim(player: Player, target: Node3D, distance: float,
		floor_y: float = 0.05) -> void:
	var target_pos := target.global_position
	player.global_position = Vector3(target_pos.x, floor_y, target_pos.z + distance)
	var eye := player.global_position + Vector3(0, 1.62, 0)
	var direction := (target_pos - eye).normalized()
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.head.rotation.x = asin(clampf(direction.y, -1.0, 1.0))


func _finish(failures: Array[String]) -> void:
	if failures.is_empty():
		print("SMOKE OK: hitos 0, 1, 2, 3, 4, 5 y 6")
		quit(0)
	else:
		for failure in failures:
			push_error("FALLO: " + failure)
		quit(1)


func _check(condition: bool, label: String, failures: Array[String]) -> void:
	if condition:
		print("OK  " + label)
	else:
		failures.append(label)


func _call_float(object: Object, method: String) -> float:
	if object == null or not object.has_method(method):
		return -1.0
	return float(object.call(method))


func _call_string(object: Object, method: String) -> String:
	if object == null or not object.has_method(method):
		return ""
	return String(object.call(method))


func _number(object: Object, property: StringName, fallback: float) -> float:
	var value: Variant = object.get(property)
	if value == null:
		return fallback
	return float(value)


func _count_budget(root_node: Node) -> Dictionary:
	var triangles := 0
	var draws := 0
	for node in root_node.find_children("*", "", true, false):
		if node is Node3D and not (node as Node3D).is_visible_in_tree():
			continue
		if node is MultiMeshInstance3D:
			var multimesh := (node as MultiMeshInstance3D).multimesh
			if multimesh != null and multimesh.mesh != null:
				triangles += _mesh_triangles(multimesh.mesh) * multimesh.instance_count
				draws += 1
		elif node is MeshInstance3D:
			var mesh := (node as MeshInstance3D).mesh
			if mesh != null:
				triangles += _mesh_triangles(mesh)
				draws += 1
		elif node is GPUParticles3D:
			var particles := node as GPUParticles3D
			if particles.draw_pass_1 != null:
				triangles += _mesh_triangles(particles.draw_pass_1) * particles.amount
			draws += 1
		elif node is Label3D:
			draws += 1
	return {"triangles": triangles, "draws": draws}


func _mesh_triangles(mesh: Mesh) -> int:
	return mesh.get_faces().size() / 3
