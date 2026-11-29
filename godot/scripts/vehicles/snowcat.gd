class_name Snowcat
extends RigidBody3D
## Snowcat de orugas: suspensión por rayos, tracción diferencial y cabina co-op.
## El conductor se resuelve por distancia dentro del grupo "player": no hay singleton global.

signal driver_changed(player: Player)
signal headlights_toggled(on: bool)
signal plow_changed(raised: bool)

const MODEL_PATH := "res://assets/models/snowcat.glb"
const ITEM_LAYER := 4
const WHEEL_RADIUS := 0.34
const SPEED_DRAG := 12000.0
const IMPACT_THRESHOLD := 1200.0
const IMPACT_FULL_SCALE := 9000.0
const IMPACT_DEBOUNCE := 0.25

@export var engine_force: float = 9000.0
@export var reverse_force: float = 4200.0
@export var max_speed: float = 14.0
@export var max_reverse_speed: float = 5.0
@export var steer_differential: float = 0.8
@export var pivot_torque: float = 5200.0
@export var suspension_stiffness: float = 9000.0
@export var suspension_damping: float = 1700.0
@export var suspension_rest: float = 1.0
@export var suspension_travel: float = 0.42
@export var lateral_grip: float = 5200.0
@export var deep_snow_traction: float = 0.55
@export var packed_traction: float = 1.0
@export var brake_force: float = 2400.0
@export var brake_torque: float = 1200.0
@export var cargo_grip: float = 3.5
@export var look_sensitivity: float = 0.0022
@export var look_limit: float = 0.6

var driver: Player = null
var throttle: float = 0.0
var steer: float = 0.0
var braking: bool = false
var headlights_on: bool = true
var plow_raised: bool = false
var speed_left: float = 0.0
var speed_right: float = 0.0
var grounded: bool = false
var debug_eye_clearance: float = 0.0
var debug_traction_calls: int = 0
var debug_total_spring: float = 0.0

@onready var suspension: Node3D = $Suspension
@onready var cab_camera_rig: Node3D = $CabCameraRig
@onready var cab_camera: Camera3D = $CabCameraRig/Camera3D
@onready var cab_interactable: Interactable = $CabInteractable
@onready var cargo_bed: Area3D = $Cargo_Bed
@onready var model_root: Node3D = $ModelRoot
@onready var fallback: Node3D = $Fallback

var _rays: Array[RayCast3D] = []
var _cargo: Array[RigidBody3D] = []
var _wheels_l: Array[Node3D] = []
var _wheels_r: Array[Node3D] = []
var _headlights: Array[SpotLight3D] = []
var _parts: Dictionary[String, Node3D] = {}
var _terrain_probe: TerrainMap = null
var _track_method: String = ""
var _audio: SnowcatAudio = null
var _impact: float = 0.0
var _impact_cooldown: float = 0.0
var debug_impact_count: int = 0
var _was_braking: bool = false
var _beacon_light: OmniLight3D = null
var _beacon_bulb: MeshInstance3D = null
var _beacon_phase: float = 0.0
var _look_yaw: float = 0.0
var _look_pitch: float = 0.0
var _driver_eye: Node3D = null
var _door_point: Node3D = null
var _eye_clearance: float = INF
var _plow_rest: Vector3 = Vector3.ZERO
var _door_l_rest: Vector3 = Vector3.ZERO
var _door_r_rest: Vector3 = Vector3.ZERO


func _ready() -> void:
	add_to_group("snowcat")
	contact_monitor = true
	max_contacts_reported = 8
	_collect_rays()
	_load_model()
	_collect_visuals()
	_driver_eye = _part("DriverEye")
	_door_point = get_node_or_null("DoorPoint") as Node3D
	_eye_clearance = _min_eye_clearance()
	debug_eye_clearance = _eye_clearance
	for child in get_children():
		if child is SnowcatAudio:
			_audio = child as SnowcatAudio
			break
	cab_interactable.activated.connect(_on_cab_activated)
	cargo_bed.body_entered.connect(_on_cargo_entered)
	cargo_bed.body_exited.connect(_on_cargo_exited)
	_store_rest_transforms()
	_apply_driver_state(false)
	set_headlights(true)


func _exit_tree() -> void:
	if driver != null and is_instance_valid(driver) and driver.is_inside_tree():
		_restore_player(driver, driver.global_position)
	driver = null


# ---------------------------------------------------------------- API pública

func enter(player: Player) -> void:
	if player == null or not is_instance_valid(player):
		return
	if driver != null or not _can_enter(player):
		# Un operador rechazado no debe robarle la cámara al conductor.
		if driver != null:
			cab_camera.current = true
		return
	driver = player
	player.velocity = Vector3.ZERO
	player.set_physics_process(false)
	player.set_process(false)
	player.set_process_input(false)
	player.set_process_unhandled_input(false)
	player.collision.disabled = true
	player.visible = false
	player.camera.current = false
	# El cuerpo se queda oculto donde estaba: solo la mirada se ancla al ojo.
	if _driver_eye != null:
		cab_camera_rig.position = _driver_eye.position
	cab_camera_rig.rotation = (global_transform.basis.inverse()
		* player.camera.global_transform.basis).get_euler()
	_look_yaw = 0.0
	_look_pitch = 0.0
	cab_camera.near = 0.12
	cab_camera.current = true
	cab_interactable.enabled = false
	_apply_driver_state(true)
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_tween_doors(true)
	_emit_audio("start", 1.0)
	driver_changed.emit(driver)


func exit() -> void:
	if driver == null:
		return
	var exit_origin := cab_camera_rig.global_position - global_transform.basis.x * 1.15
	var exit_pos := _find_ground(exit_origin)
	if exit_pos == Vector3.INF:
		exit_pos = _find_ground(cab_camera_rig.global_position + global_transform.basis.x * 1.15)
	if exit_pos == Vector3.INF:
		return
	var player := driver
	driver = null
	cab_camera.current = false
	# Inversión de la transición: el jugador recupera el control con la mirada actual.
	var view := (global_transform.basis * cab_camera_rig.transform.basis).get_euler()
	player.rotation.y = view.y
	player._pitch = clampf(view.x, -1.45, 1.45)
	player.head.rotation.x = player._pitch
	_restore_player(player, exit_pos)
	cab_interactable.enabled = true
	_apply_driver_state(false)
	_tween_doors(false)
	_emit_audio("stop", 1.0)
	driver_changed.emit(null)


func get_driver() -> Player:
	return driver


func is_driving() -> bool:
	return driver != null


func set_headlights(on: bool) -> void:
	if headlights_on == on:
		return
	headlights_on = on
	for light in _headlights:
		light.visible = on
	headlights_toggled.emit(on)


func toggle_headlights() -> void:
	set_headlights(not headlights_on)


func set_plow_raised(value: bool) -> void:
	if plow_raised == value:
		return
	plow_raised = value
	var blade := _part("Plow_Blade")
	if blade != null:
		var target := _plow_rest + Vector3(0.0, 0.68, 0.14) if value else _plow_rest
		var tilt := -0.16 if value else 0.0
		var tween := create_tween()
		tween.tween_property(blade, "position", target, 0.4)
		tween.parallel().tween_property(blade, "rotation", Vector3(tilt, 0.0, 0.0), 0.4)
	plow_changed.emit(value)
	_emit_audio("plow", 0.8)


func _emit_audio(kind: String, strength: float) -> void:
	if _audio != null:
		_audio.trigger_event(kind, strength)


func _report_impact(impulse: float) -> void:
	if _impact_cooldown > 0.0:
		return
	_impact_cooldown = IMPACT_DEBOUNCE
	debug_impact_count += 1
	var strength := clampf(impulse / IMPACT_FULL_SCALE, 0.0, 1.0)
	_impact = maxf(_impact, strength)
	_emit_audio("impact", strength)


## Umbral sobre los impulsos de contacto reales; el debounce evita reiniciar la envolvente.
func _check_impacts(state: Object) -> void:
	if _impact_cooldown > 0.0:
		return
	for i in int(state.call("get_contact_count")):
		var impulse: Vector3 = state.call("get_contact_impulse", i)
		if impulse.length() > IMPACT_THRESHOLD:
			_report_impact(impulse.length())
			return


# ---------------------------------------------------------------- entrada

func _unhandled_input(event: InputEvent) -> void:
	if driver == null:
		return
	if event.is_action_pressed("interact") or event.is_action_pressed("ui_cancel"):
		exit()
		return
	if event.is_action_pressed("flashlight"):
		toggle_headlights()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_Q:
			set_plow_raised(true)
		elif key.keycode == KEY_R:
			set_plow_raised(false)
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_look_yaw = clampf(_look_yaw - motion.relative.x * look_sensitivity, -look_limit, look_limit)
		_look_pitch = clampf(_look_pitch - motion.relative.y * look_sensitivity, -look_limit * 0.6, look_limit * 0.6)


func _physics_process(delta: float) -> void:
	if driver != null:
		throttle = _throttle_axis()
		steer = _steer_axis()
		braking = Input.is_action_pressed("jump") or Input.is_action_pressed("ui_accept")
	else:
		throttle = 0.0
		steer = 0.0
		braking = true
	if driver != null and braking and not _was_braking:
		_emit_audio("brake", 0.7)
	_was_braking = braking
	_impact = maxf(0.0, _impact - delta * 2.0)
	_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	_restrain_cargo()
	if _audio != null:
		_audio.update_state(is_driving(), throttle, linear_velocity.length(), grounded,
			braking, _impact)


func _throttle_axis() -> float:
	var value := 0.0
	if Input.is_action_pressed("move_forward") or Input.is_action_pressed("ui_up") or Input.is_key_pressed(KEY_W):
		value += 1.0
	if Input.is_action_pressed("move_back") or Input.is_action_pressed("ui_down") or Input.is_key_pressed(KEY_S):
		value -= 1.0
	return value


func _steer_axis() -> float:
	var value := 0.0
	if Input.is_action_pressed("move_right") or Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D):
		value += 1.0
	if Input.is_action_pressed("move_left") or Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A):
		value -= 1.0
	return value


# ---------------------------------------------------------------- física

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	debug_traction_calls = 0
	var forward := -transform.basis.z
	var right := transform.basis.x
	var up := transform.basis.y
	var origin := state.transform.origin
	var drive := engine_force if throttle > 0.0 else reverse_force
	var total_spring := 0.0
	var normal_sum := Vector3.ZERO
	var left_traction := 0.0
	var right_traction := 0.0
	var left_speed := 0.0
	var left_contacts := 0
	var right_speed := 0.0
	var right_contacts := 0
	var roll_front := 0.0
	var roll_middle := 0.0
	var roll_rear := 0.0
	var grounded_count := 0

	for ray in _rays:
		ray.force_raycast_update()
		if not ray.is_colliding():
			continue
		var point := ray.get_collision_point()
		var normal := ray.get_collision_normal()
		var distance: float = point.distance_to(ray.global_position)
		var compression := clampf(
			(suspension_rest + suspension_travel * 0.5 - distance) / suspension_travel, 0.0, 1.0)
		var relative := point - origin
		var point_velocity := state.linear_velocity + state.angular_velocity.cross(relative)
		var normal_speed := point_velocity.dot(normal)
		var damping := suspension_damping if normal_speed < 0.0 else suspension_damping * 0.4
		var spring := clampf(suspension_stiffness * compression - damping * normal_speed,
			0.0, suspension_stiffness * 1.2)
		state.apply_force(normal * spring, relative)
		total_spring += spring
		normal_sum += normal

		var side := 1.0 if ray.position.x >= 0.0 else -1.0
		var road := _track_factor(point.x, point.z)
		var factor := lerpf(deep_snow_traction, packed_traction, road)
		var differential := 1.0 + steer * side * steer_differential
		var side_traction := throttle * drive * factor * differential
		if braking or driver == null:
			side_traction = 0.0
		var roll_side := compression if side < 0.0 else -compression
		if ray.position.z < -0.75:
			roll_front += roll_side
		elif ray.position.z > 0.75:
			roll_rear += roll_side
		else:
			roll_middle += roll_side
		if side > 0.0:
			right_traction += side_traction
			right_speed += point_velocity.dot(forward)
			right_contacts += 1
		else:
			left_traction += side_traction
			left_speed += point_velocity.dot(forward)
			left_contacts += 1
		grounded_count += 1

	debug_total_spring = total_spring
	grounded = grounded_count >= 3
	speed_left = left_speed / maxf(1.0, float(left_contacts))
	speed_right = right_speed / maxf(1.0, float(right_contacts))

	if grounded:
		var average_normal := (normal_sum / float(grounded_count)).normalized()
		var slope_forward := (forward - average_normal * forward.dot(average_normal)).normalized()
		var traction := (left_traction + right_traction) / float(grounded_count)
		var lateral := -state.linear_velocity.dot(right) * lateral_grip
		var mu := lerpf(0.55, 1.0, _track_factor(origin.x, origin.z))
		var drive_force := slope_forward * traction + right * lateral
		var limit_force := mu * total_spring
		if drive_force.length() > limit_force:
			drive_force = drive_force.normalized() * limit_force
		state.apply_force(drive_force, Vector3.ZERO)
		if not is_zero_approx(traction):
			debug_traction_calls = 1
			var differential_torque := (right_traction - left_traction) * 0.08
			state.apply_torque(up * (-differential_torque))
		var roll := roll_front + roll_middle + roll_rear
		if not is_zero_approx(roll):
			state.apply_torque(forward * (roll * suspension_stiffness * 0.15))

	var forward_speed := state.linear_velocity.dot(forward)
	var limit := max_speed if throttle >= 0.0 else max_reverse_speed
	var excess := maxf(0.0, absf(forward_speed) - limit)
	if excess > 0.0:
		state.apply_force(-forward * signf(forward_speed) * excess * SPEED_DRAG, Vector3.ZERO)
	if absf(forward_speed) > limit + 2.0:
		# Red de seguridad: el arrastre ya suaviza el límite en condiciones normales.
		var corrected := state.linear_velocity
		corrected -= forward * (forward_speed - signf(forward_speed) * (limit + 2.0))
		state.linear_velocity = corrected
	if grounded and absf(steer) > 0.2 and absf(forward_speed) < 1.5 and not braking:
		state.apply_torque(up * (-steer * pivot_torque))
	elif not grounded:
		state.apply_torque(up * (-steer * pivot_torque * 0.3))

	if braking or driver == null:
		var scale := 2.0 if driver == null else 1.0
		var horizontal := Vector3(state.linear_velocity.x, 0.0, state.linear_velocity.z)
		state.apply_force(-horizontal * brake_force * scale, Vector3.ZERO)
		state.apply_torque(-state.angular_velocity * brake_torque * scale)
	_check_impacts(state)


func _track_factor(x: float, z: float) -> float:
	# TerrainMap expone road_factor; track_factor se usará si se añade más adelante.
	if _terrain_probe == null:
		_terrain_probe = TerrainMap.new()
		if _terrain_probe.has_method("track_factor"):
			_track_method = "track_factor"
		elif _terrain_probe.has_method("road_factor"):
			_track_method = "road_factor"
	if _track_method == "track_factor":
		return clampf(float(_terrain_probe.call("track_factor", x, z)), 0.0, 1.0)
	if _track_method == "road_factor":
		return clampf(TerrainMap.road_factor(x, z), 0.0, 1.0)
	return 0.0


# ---------------------------------------------------------------- carga

func _on_cargo_entered(body: Node3D) -> void:
	var rigid := body as RigidBody3D
	if rigid != null and not _cargo.has(rigid):
		_cargo.append(rigid)


func _on_cargo_exited(body: Node3D) -> void:
	_cargo.erase(body as RigidBody3D)


func _restrain_cargo() -> void:
	var grip: float = clampf(cargo_grip * get_physics_process_delta_time(), 0.0, 1.0)
	for body in _cargo:
		if not is_instance_valid(body):
			_cargo.erase(body)
			continue
		var rigid := body as RigidBody3D
		if rigid == null:
			continue
		var carried_velocity := linear_velocity + angular_velocity.cross(rigid.global_position - global_position)
		rigid.linear_velocity = rigid.linear_velocity.lerp(carried_velocity, grip)


# ---------------------------------------------------------------- visual

func _collect_rays() -> void:
	_rays.clear()
	for child in suspension.get_children():
		var ray := child as RayCast3D
		if ray != null:
			_rays.append(ray)


func _collect_visuals() -> void:
	_wheels_l.clear()
	_wheels_r.clear()
	_headlights.clear()
	for i in 5:
		var wl := _part("Wheel_L_%02d" % (i + 1))
		var wr := _part("Wheel_R_%02d" % (i + 1))
		if wl != null:
			_wheels_l.append(wl)
		if wr != null:
			_wheels_r.append(wr)
	for child in get_children():
		var light := child as SpotLight3D
		if light != null:
			_headlights.append(light)
	var headlights_root := get_node_or_null("Headlights")
	if headlights_root != null:
		for child in headlights_root.get_children():
			var light := child as SpotLight3D
			if light != null and not _headlights.has(light):
				_headlights.append(light)
	_beacon_light = get_node_or_null("Beacon/Light") as OmniLight3D
	_beacon_bulb = get_node_or_null("Beacon/Beacon_Bulb") as MeshInstance3D


func _load_model() -> void:
	if not ResourceLoader.exists(MODEL_PATH):
		return
	var packed := load(MODEL_PATH) as PackedScene
	if packed == null:
		return
	model_root.add_child(packed.instantiate())
	fallback.visible = false
	_parts.clear()


func _part(name: String) -> Node3D:
	if _parts.has(name):
		return _parts[name] as Node3D
	var found := _find_part(self, name)
	if found != null:
		_parts[name] = found
	return found


func _find_part(node: Node, name: String) -> Node3D:
	if node.name == name and node is Node3D:
		return node as Node3D
	for child in node.get_children():
		var found := _find_part(child, name)
		if found != null:
			return found
	return null


func _store_rest_transforms() -> void:
	var blade := _part("Plow_Blade")
	if blade != null:
		_plow_rest = blade.position
	var door_l := _part("Door_L")
	if door_l != null:
		_door_l_rest = door_l.rotation
	var door_r := _part("Door_R")
	if door_r != null:
		_door_r_rest = door_r.rotation


func _tween_doors(open: bool) -> void:
	_emit_audio("door", 0.7)
	var tween := create_tween()
	var door_l := _part("Door_L")
	var door_r := _part("Door_R")
	var angle := -0.85 if open else 0.0
	if door_l != null:
		tween.tween_property(door_l, "rotation", _door_l_rest + Vector3(0.0, angle, 0.0), 0.22)
	if door_r != null:
		tween.parallel().tween_property(door_r, "rotation", _door_r_rest + Vector3(0.0, -angle, 0.0), 0.22)


func _process(delta: float) -> void:
	var wheel_l_speed := speed_left / WHEEL_RADIUS
	var wheel_r_speed := speed_right / WHEEL_RADIUS
	for wheel in _wheels_l:
		wheel.rotate_x(wheel_l_speed * delta)
	for wheel in _wheels_r:
		wheel.rotate_x(wheel_r_speed * delta)
	_scroll_track("Track_L", speed_left, delta)
	_scroll_track("Track_R", speed_right, delta)
	_update_beacon(delta)
	if driver != null and _driver_eye != null:
		var blend := 1.0 - exp(-12.0 * delta)
		cab_camera_rig.position = cab_camera_rig.position.lerp(_driver_eye.position, blend)
		cab_camera_rig.rotation = cab_camera_rig.rotation.lerp(
			Vector3(_look_pitch, _look_yaw, 0.0), blend)


func _active_material(instance: MeshInstance3D) -> StandardMaterial3D:
	# El GLB expone el material en la superficie del mesh; material_override es del fallback.
	var material := instance.get_active_material(0) as StandardMaterial3D
	if material != null:
		return material
	return instance.material_override as StandardMaterial3D


func _scroll_track(name: String, speed: float, delta: float) -> void:
	var track := _part(name) as MeshInstance3D
	if track == null:
		return
	var material := _active_material(track)
	if material == null:
		return
	material.uv1_offset.x -= speed * delta * 0.12


func _update_beacon(delta: float) -> void:
	if _beacon_light == null:
		return
	_beacon_phase = fmod(_beacon_phase + delta, 1.4)
	var pulse := pow(maxf(0.0, sin(_beacon_phase / 1.4 * TAU)), 6.0)
	_beacon_light.light_energy = lerpf(0.15, 3.2, pulse)
	if _beacon_bulb != null:
		var material := _active_material(_beacon_bulb)
		if material != null:
			material.emission_energy_multiplier = lerpf(0.3, 4.0, pulse)


# ---------------------------------------------------------------- estado

func _apply_driver_state(driving: bool) -> void:
	linear_damp = 0.05 if driving else 3.0
	angular_damp = 2.5 if driving else 6.0
	sleeping = false


func _restore_player(player: Player, position: Vector3) -> void:
	if player.is_inside_tree():
		player.global_position = position
	player.velocity = Vector3.ZERO
	player.collision.disabled = false
	player.visible = true
	player.camera.current = true
	player.set_physics_process(true)
	player.set_process(true)
	player.set_process_input(true)
	player.set_process_unhandled_input(true)
	if player.has_method("_clear_focus"):
		player.call("_clear_focus")
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _on_cab_activated(_source: Interactable) -> void:
	if driver != null:
		return
	for node in get_tree().get_nodes_in_group("player"):
		var candidate := node as Player
		if candidate != null and _can_enter(candidate):
			enter(candidate)
			return


func _can_enter(player: Player) -> bool:
	if player == null or _door_point == null:
		return false
	if player.global_position.distance_to(_door_point.global_position) > 3.0:
		return false
	return player.has_line_of_sight_to(_door_point.global_position, [self])


func _find_ground(point: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(point, point + Vector3.DOWN * 3.0, 1)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return Vector3.INF
	var position: Vector3 = hit.get("position", Vector3.INF)
	return Vector3(position.x, position.y + 0.05, position.z)


func _min_eye_clearance() -> float:
	if _driver_eye == null:
		return INF
	var nearest := INF
	for child in model_root.find_children("*", "MeshInstance3D", true, false):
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
			nearest = minf(nearest, _driver_eye.global_position.distance_to(
				instance.global_transform * vertex))
	return nearest
