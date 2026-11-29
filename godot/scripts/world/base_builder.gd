class_name BaseBuilder
extends Node3D
## Construye la estación Kenoma (+20 % ampliada, ala en voladizo elevada) sobre el valle
## terraformado de TerrainBuilder, agrupando geometría por material y colisión única.

const WALL_HEIGHT := BaseLayout.WALL_HEIGHT
const LEVEL_HEIGHT := BaseLayout.LEVEL_HEIGHT
const SIGNAL_Y := BaseLayout.SIGNAL_Y
const WALL_THICKNESS := 0.25
const FLOOR_THICKNESS := 0.2

const KIT_WALL := preload("res://assets/models/kit/wall_brutalist_4m.glb")
const KIT_PIER := preload("res://assets/models/kit/cantilever_pier_v.glb")
const KIT_WINDOW := preload("res://assets/models/kit/window_bay_sloped_3m.glb")
const KIT_FASCIA := preload("res://assets/models/kit/fascia_parapet_4m.glb")
const KIT_TRAY := preload("res://assets/models/kit/ceiling_beam_tray.glb")
const KIT_CABLES := preload("res://assets/models/kit/cable_catenary_run.glb")
const KIT_DOOR := preload("res://assets/models/kit/door_bulkhead_heavy.glb")
const KIT_LAMP := preload("res://assets/models/kit/pendant_industrial_lamp.glb")
const KIT_DETAIL := preload("res://assets/models/kit/signal_room_detail.glb")
const KIT_PILASTER := preload("res://assets/models/kit/wall_corner_pilaster.glb")
const SNOWCAT_SCENE := preload("res://scenes/vehicles/snowcat.tscn")
const PINE_SCENES := [
	preload("res://assets/models/kit/pine_snow_v1.glb"),
	preload("res://assets/models/kit/pine_snow_v2.glb"),
	preload("res://assets/models/kit/pine_snow_v3.glb"),
	preload("res://assets/models/kit/pine_snow_v4.glb"),
	preload("res://assets/models/kit/pine_snow_v5.glb"),
	preload("res://assets/models/kit/pine_snow_v6.glb"),
]
const PINE_HEIGHTS := [12.40, 11.612, 15.188, 8.916, 13.295, 14.108]
const PINE_LOD_DISTANCE := 170.0

# Kit P4: rocas, nieve y balizamiento (materiales PBR propios del GLB).
const KIT_ROCK_SLAB := preload("res://assets/models/kit/rock_outcrop_slab_v1.glb")
const KIT_ROCK_CRAG := preload("res://assets/models/kit/rock_outcrop_crag_v2.glb")
const KIT_ROCK_BOULDERS := preload("res://assets/models/kit/rock_boulder_cluster_v3.glb")
const KIT_ROCK_SCREE := preload("res://assets/models/kit/rock_scree_low_v4.glb")
const KIT_SNOW_TONGUE := preload("res://assets/models/kit/snow_drift_tongue_v1.glb")
const KIT_SNOW_BANK := preload("res://assets/models/kit/snow_drift_bank_v2.glb")
const KIT_SNOW_BERM := preload("res://assets/models/kit/snow_berm_road_v3.glb")
const KIT_DEADFALL := preload("res://assets/models/kit/pine_deadfall_snow_v1.glb")
const KIT_TRAIL_MARKER := preload("res://assets/models/kit/trail_marker_pole_v1.glb")
const KIT_ROAD_LAMP := preload("res://assets/models/kit/road_lamp_pole_v1.glb")
const KIT_SURVEY_CAIRN := preload("res://assets/models/kit/survey_cairn_pylon_v1.glb")
const KIT_HAZARD_BARRIER := preload("res://assets/models/kit/hazard_barrier_snow_v1.glb")

const ZONE_NAMES := {
	"signal": "SALA DE CONTROL DE SEÑALES",
	"drone_terrace": "TERRAZA DEL DRON",
	"upper_hall": "PASILLO PRINCIPAL",
	"server_room": "SALA DE SERVIDORES",
	"living": "ZONA DE DESCANSO Y COCINA",
	"bath": "BAÑO",
	"garage": "GARAJE DEL SNOWCAT",
	"lobby": "VESTÍBULO DE ENTRADA",
	"storage_ground": "ALMACÉN DE SUMINISTROS",
	"stairwell": "ESCALERA CENTRAL",
	"power_room": "CUARTO DE ENERGÍA Y BREAKER",
	"entrance": "ENTRADA PRINCIPAL",
	"alt_drop_zone": "ENTREGA EXTERIOR",
	"roof_access": "ACCESO AL TEJADO",
	"roof": "TEJADO",
}

const WARM_LIGHT := Color(1.0, 0.75, 0.42)
const NEUTRAL_LIGHT := Color(1.0, 0.84, 0.62)
const COOL_LIGHT := Color(0.68, 0.82, 0.96)
const DIM_HALL_LIGHT := Color(0.95, 0.78, 0.56)

var zones: Dictionary = {}
var room_count: int = 0

var _materials: Dictionary = {}
var _box_batches: Dictionary = {}
var _dish_transforms: Array[Transform3D] = []
var _rock_transforms: Array[Transform3D] = []
var _pine_transforms: Dictionary = {}
var _collision: StaticBody3D
var _kit_root: Node3D
var _far_beacon_mat: StandardMaterial3D
var _far_beacon_light: OmniLight3D
var _beacon_phase := 0.0


func _ready() -> void:
	room_count = BaseLayout.room_count()
	_make_materials()
	_collision = StaticBody3D.new()
	_collision.name = "Collision"
	add_child(_collision)

	var terrain := TerrainBuilder.new()
	terrain.name = "Terrain"
	add_child(terrain)

	_build_rooms()
	_build_special_zones()
	_build_walls()
	_build_platforms()
	_build_cantilever_structure()
	_build_stairs()
	_build_roof()
	_build_props()
	_build_signal_room()
	_build_exterior()
	_build_valley_spine()
	_flush_batches()
	_build_wear_decals()
	_build_lights()


## Único efecto animado del builder: destello lento de la baliza lejana (visual, sin estado de juego).
func _process(delta: float) -> void:
	if _far_beacon_mat == null:
		return
	_beacon_phase = fmod(_beacon_phase + delta, 6.0)
	var pulse := pow(maxf(0.0, sin(_beacon_phase / 6.0 * TAU)), 4.0)
	_far_beacon_mat.emission_energy_multiplier = lerpf(0.25, 4.5, pulse)
	if _far_beacon_light != null:
		_far_beacon_light.light_energy = lerpf(0.2, 3.2, pulse)
		_far_beacon_light.omni_range = lerpf(10.0, 30.0, pulse)


func _make_materials() -> void:
	_materials["wall"] = _pbr_material(Color(0.34, 0.34, 0.33), 0.0, 0.86,
		198301, 0.45, 0.10, 0.85, 0.92, 1.0, 0.35)
	_materials["floor"] = _pbr_material(Color(0.26, 0.25, 0.23), 0.0, 0.88,
		198302, 0.55, 0.08, 0.95, 0.93, 0.9, 0.35)
	_materials["ceiling"] = _pbr_material(Color(0.30, 0.28, 0.25), 0.0, 0.92,
		198303, 0.60, 0.03, 1.10, 0.95, 0.5, 0.25)
	_materials["metal"] = _pbr_material(Color(0.26, 0.29, 0.32), 0.55, 0.45,
		198304, 0.80, 0.04, 1.60, 0.94, 0.6, 0.30)
	_materials["dark_metal"] = _pbr_material(Color(0.09, 0.10, 0.11), 0.70, 0.42,
		198305, 0.90, 0.04, 1.70, 0.94, 0.6, 0.30)
	_materials["screen"] = _material(Color(0.03, 0.10, 0.09), 0.0, 0.35, Color(0.10, 0.32, 0.24), 0.30)
	_materials["light"] = _material(Color(1.0, 0.78, 0.52), 0.0, 0.4, Color(1.0, 0.62, 0.30), 1.6)
	_materials["snow"] = _pbr_material(Color(0.66, 0.74, 0.86), 0.0, 0.86,
		198306, 0.70, 0.16, 0.80, 0.96, 1.1, 0.30)
	_materials["rock"] = _pbr_material(Color(0.28, 0.30, 0.34), 0.0, 0.92,
		198307, 0.50, 0.32, 0.55, 0.82, 2.0, 0.55)
	_materials["pine"] = _pbr_material(Color(0.06, 0.12, 0.09), 0.0, 0.90,
		198308, 0.90, 0.20, 1.30, 0.85, 1.0, 0.40)
	_materials["roof"] = _pbr_material(Color(0.24, 0.26, 0.28), 0.0, 0.90,
		198309, 0.65, 0.12, 0.90, 0.90, 1.0, 0.35)
	_materials["wood"] = _pbr_material(Color(0.30, 0.20, 0.13), 0.0, 0.78,
		198310, 0.90, 0.06, 1.80, 0.90, 0.8, 0.30)
	_materials["porcelain"] = _pbr_material(Color(0.62, 0.64, 0.66), 0.05, 0.40,
		198311, 0.50, 0.02, 1.60, 0.96, 0.4, 0.20)
	_materials["rug"] = _material(Color(0.16, 0.19, 0.23), 0.0, 0.96)
	_materials["snowcat"] = _material(Color(0.66, 0.55, 0.30), 0.25, 0.62)
	_materials["led_green"] = _material(Color(0.08, 0.8, 0.25), 0.0, 0.4, Color(0.1, 1.0, 0.3), 2.0)
	_materials["led_red"] = _material(Color(0.85, 0.08, 0.08), 0.0, 0.4, Color(1.0, 0.12, 0.1), 2.8)
	_materials["warning"] = _material(Color(0.78, 0.56, 0.10), 0.0, 0.68, Color(0.85, 0.48, 0.06), 0.5)
	_materials["paper"] = _material(Color(0.70, 0.67, 0.59), 0.0, 0.88)
	_materials["glass"] = MachineMaterials.glass()
	# Vidrio del ventanal: neutro y casi invisible (el de CRT tiñe de verde al mirar afuera).
	var window_glass := StandardMaterial3D.new()
	window_glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	window_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	window_glass.albedo_color = Color(0.82, 0.89, 1.0, 0.06)
	window_glass.roughness = 0.05
	window_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials["window_glass"] = window_glass
	_materials["cold"] = _material(Color(0.10, 0.18, 0.28), 0.0, 0.9, Color(0.12, 0.24, 0.38), 0.75)
	var pine_vc := _material(Color.WHITE, 0.0, 0.90)
	pine_vc.vertex_color_use_as_albedo = true
	pine_vc.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials["pine_vc"] = pine_vc


func _pbr_material(color: Color, metallic: float, roughness: float,
		noise_seed: int, freq: float, normal_strength: float,
		triplanar_scale: float, min_albedo_lum: float,
		bump_strength := 1.0, albedo_contrast := 0.35) -> StandardMaterial3D:
	var albedo_noise := FastNoiseLite.new()
	albedo_noise.seed = noise_seed
	albedo_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	albedo_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	albedo_noise.fractal_octaves = 3
	albedo_noise.frequency = freq

	# La mancha de color y el relieve usan ruidos distintos: compartirlos daba cráteres.
	var bump_noise := FastNoiseLite.new()
	bump_noise.seed = noise_seed + 1777
	bump_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	bump_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	bump_noise.fractal_octaves = 2
	bump_noise.frequency = freq * 1.6

	var lum_low := lerpf(1.0, min_albedo_lum, albedo_contrast)
	var grad := Gradient.new()
	grad.set_color(0, Color(lum_low, lum_low, lum_low))
	grad.set_color(1, Color(1.0, 1.0, 1.0))

	var albedo_tex := NoiseTexture2D.new()
	albedo_tex.width = 256
	albedo_tex.height = 256
	albedo_tex.seamless = true
	albedo_tex.color_ramp = grad
	albedo_tex.noise = albedo_noise

	var normal_tex := NoiseTexture2D.new()
	normal_tex.width = 256
	normal_tex.height = 256
	normal_tex.seamless = true
	normal_tex.as_normal_map = true
	normal_tex.bump_strength = bump_strength
	normal_tex.noise = bump_noise

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.albedo_texture = albedo_tex
	mat.metallic = metallic
	mat.roughness = roughness
	mat.normal_enabled = true
	mat.normal_scale = normal_strength
	mat.normal_texture = normal_tex
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(triplanar_scale, triplanar_scale, triplanar_scale)
	return mat


func _material(color: Color, metallic: float, roughness: float,
		emission := Color.BLACK, emission_energy := 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	if emission != Color.BLACK:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emission_energy
	return mat


func _build_rooms() -> void:
	for room_variant in BaseLayout.ROOMS:
		var room: Dictionary = room_variant
		var id := StringName(room["id"])
		var x := float(room["x"])
		var z := float(room["z"])
		var w := float(room["w"])
		var d := float(room["d"])
		var y := float(room["y"])
		var cx := x + w * 0.5
		var cz := z + d * 0.5
		if bool(room.get("floor", true)):
			_box("floor", Vector3(cx, y - 0.1, cz), Vector3(w, FLOOR_THICKNESS, d))
		if bool(room.get("ceiling", true)):
			_box("ceiling", Vector3(cx, y + WALL_HEIGHT + 0.1, cz), Vector3(w, FLOOR_THICKNESS, d))

		var light_color := NEUTRAL_LIGHT
		var light_energy := 1.55
		var light_range := maxf(w, d)
		match id:
			&"signal":
				light_color = WARM_LIGHT
				light_energy = 0.78
				light_range = 20.0
			&"living":
				light_color = WARM_LIGHT
				light_energy = 0.92
				light_range = 15.0
			&"garage":
				light_color = WARM_LIGHT
				light_energy = 0.85
				light_range = 18.0
			&"upper_hall":
				light_color = DIM_HALL_LIGHT
				light_energy = 0.95
				light_range = 17.0
			&"server_room":
				light_color = COOL_LIGHT
				light_energy = 0.95
				light_range = 16.0
			&"power_room":
				light_color = COOL_LIGHT
				light_energy = 1.15
				light_range = 17.0
			&"drone_terrace":
				light_color = WARM_LIGHT
				light_energy = 1.05
				light_range = 16.0
		_zone(id, String(room["label"]), Vector3(cx, y + 0.15, cz), light_range, light_color, light_energy)

		# Pozos de luz cálida y contraste con penumbra en estancias grandes.
		if id == &"signal":
			_zone_light(Vector3(-15.0, SIGNAL_Y + 3.6, -24.0), 12.0, 0.65, WARM_LIGHT)
			_zone_light(Vector3(-2.0, SIGNAL_Y + 3.6, -24.0), 12.0, 0.65, WARM_LIGHT)
			_zone_light(Vector3(-15.0, SIGNAL_Y + 3.6, -16.0), 11.0, 0.55, WARM_LIGHT)
		elif id == &"living":
			_spot_light("LivingTableSpot", Vector3(4.5, 8.25, 0.0), Vector3(4.5, 4.4, 0.0),
				9.0, 56.0, 2.7, WARM_LIGHT, false)
		elif id == &"garage":
			_spot_light("GarageSnowcatSpot", Vector3(10.5, 4.10, -16.8), Vector3(10.5, 0.0, -16.8),
				12.0, 62.0, 3.2, WARM_LIGHT, true)
		elif id == &"upper_hall":
			_zone_light(Vector3(-13.5, 8.1, -9.5), 11.0, 0.70, DIM_HALL_LIGHT)
			_zone_light(Vector3(13.5, 8.1, -9.5), 11.0, 0.65, COOL_LIGHT)
		elif id == &"stairwell":
			_zone_light(Vector3(27.5, 3.4, -3.0), 15.0, 1.05, NEUTRAL_LIGHT)
			_zone_light(Vector3(27.5, 7.8, -2.0), 15.0, 1.15, NEUTRAL_LIGHT)
			_zone_light(Vector3(27.5, -1.2, -2.0), 15.0, 0.90, COOL_LIGHT)


func _build_special_zones() -> void:
	for zone_variant in BaseLayout.SPECIAL_ZONES:
		var zone: Dictionary = zone_variant
		var id := StringName(zone["id"])
		var color := COOL_LIGHT if id == &"roof" else WARM_LIGHT
		_zone(id, String(zone["label"]),
			Vector3(float(zone["x"]), float(zone["y"]) + 0.15, float(zone["z"])),
			15.0, color, 1.25)


func _build_walls() -> void:
	for wall_variant in BaseLayout.collect_walls():
		var wall: Dictionary = wall_variant
		var axis := String(wall["axis"])
		var fixed := float(wall["fixed"])
		var start := float(wall["start"])
		var end := float(wall["end"])
		var y := float(wall["y"])
		var wall_height := float(wall.get("wall_height", WALL_HEIGHT))
		var openings: Array = []
		for door_variant in wall["doors"]:
			var door: Dictionary = door_variant
			openings.append({
				"at": float(door["at"]),
				"width": float(door["width"]),
				"bottom": 0.0,
				"height": minf(float(door["height"]), wall_height),
				"window": false,
				"open": bool(door.get("open", false)),
			})
		for window_variant in wall.get("windows", []):
			var window: Dictionary = window_variant
			openings.append({
				"at": float(window["at"]),
				"width": float(window["width"]),
				"bottom": float(window["bottom"]),
				"height": float(window["height"]),
				"window": true,
				"open": false,
			})
		openings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["at"]) < float(b["at"]))
		var cursor := start
		for opening_variant in openings:
			var opening: Dictionary = opening_variant
			var half := float(opening["width"]) * 0.5
			var d0 := maxf(start, float(opening["at"]) - half)
			var d1 := minf(end, float(opening["at"]) + half)
			if d0 > cursor + 0.01:
				_wall_segment(axis, fixed, cursor, d0, y, 0.0, wall_height)
			var bottom := float(opening["bottom"])
			var height := float(opening["height"])
			if bottom > 0.01:
				_wall_segment(axis, fixed, d0, d1, y, 0.0, bottom)
			if bottom + height < wall_height - 0.01:
				_wall_segment(axis, fixed, d0, d1, y, bottom + height,
					wall_height - bottom - height)
			if opening["window"]:
				_window_frame(axis, fixed, d0, d1, y, bottom, height)
			elif not bool(opening.get("open", false)):
				_door_frame(axis, fixed, d0, d1, y, height)
			cursor = maxf(cursor, d1)
		if cursor < end - 0.01:
			_wall_segment(axis, fixed, cursor, end, y, 0.0, wall_height)


func _wall_segment(axis: String, fixed: float, from: float, to: float,
		y: float, bottom: float, height: float) -> void:
	if to - from < 0.02 or height < 0.02:
		return
	var center := Vector3.ZERO
	var size := Vector3.ZERO
	if axis == "x":
		center = Vector3((from + to) * 0.5, y + bottom + height * 0.5, fixed)
		size = Vector3(to - from, height, WALL_THICKNESS)
	else:
		center = Vector3(fixed, y + bottom + height * 0.5, (from + to) * 0.5)
		size = Vector3(WALL_THICKNESS, height, to - from)
	_box("wall", center, size)


func _door_frame(axis: String, fixed: float, from: float, to: float,
		y: float, height: float) -> void:
	var center := Vector3.ZERO
	if axis == "x":
		center = Vector3((from + to) * 0.5, y + height * 0.5, fixed)
		_box("dark_metal", Vector3(from, y + height * 0.5, fixed),
			Vector3(0.1, height, WALL_THICKNESS + 0.06), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(to, y + height * 0.5, fixed),
			Vector3(0.1, height, WALL_THICKNESS + 0.06), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(center.x, y + height - 0.05, fixed),
			Vector3(to - from, 0.1, WALL_THICKNESS + 0.06), Basis.IDENTITY, false)
	else:
		center = Vector3(fixed, y + height * 0.5, (from + to) * 0.5)
		_box("dark_metal", Vector3(fixed, y + height * 0.5, from),
			Vector3(WALL_THICKNESS + 0.06, height, 0.1), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(fixed, y + height * 0.5, to),
			Vector3(WALL_THICKNESS + 0.06, height, 0.1), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(fixed, y + height - 0.05, center.z),
			Vector3(WALL_THICKNESS + 0.06, 0.1, to - from), Basis.IDENTITY, false)


## Hueco de ventana: marco metálico grueso, vierteaguas y cristal sólido con colisión.
func _window_frame(axis: String, fixed: float, from: float, to: float,
		y: float, bottom: float, height: float) -> void:
	var center := (from + to) * 0.5
	var mid_y := y + bottom + height * 0.5
	var span := to - from
	var depth := WALL_THICKNESS + 0.10
	var sill_depth := WALL_THICKNESS + 0.24
	if axis == "x":
		_box("dark_metal", Vector3(from, mid_y, fixed), Vector3(0.16, height, depth), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(to, mid_y, fixed), Vector3(0.16, height, depth), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(center, y + bottom + 0.06, fixed), Vector3(span, 0.12, sill_depth), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(center, y + bottom + height - 0.06, fixed), Vector3(span, 0.12, depth), Basis.IDENTITY, false)
		_box("glass", Vector3(center, mid_y, fixed),
			Vector3(span - 0.12, height - 0.1, 0.06), Basis.IDENTITY, true)
	else:
		_box("dark_metal", Vector3(fixed, mid_y, from), Vector3(depth, height, 0.16), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(fixed, mid_y, to), Vector3(depth, height, 0.16), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(fixed, y + bottom + 0.06, center), Vector3(sill_depth, 0.12, span), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(fixed, y + bottom + height - 0.06, center), Vector3(depth, 0.12, span), Basis.IDENTITY, false)
		_box("glass", Vector3(fixed, mid_y, center),
			Vector3(0.06, height - 0.1, span - 0.12), Basis.IDENTITY, true)


func _build_platforms() -> void:
	for platform_variant in BaseLayout.PLATFORMS:
		var platform: Dictionary = platform_variant
		var x := float(platform["x"])
		var z := float(platform["z"])
		var w := float(platform["w"])
		var d := float(platform["d"])
		var y := float(platform["y"])
		_box("floor", Vector3(x + w * 0.5, y - 0.1, z + d * 0.5),
			Vector3(w, FLOOR_THICKNESS, d))

	# Barandillas del pozo de acceso central en Sala de Señales (y = 6.0).
	_railing_z(-9.5, -15.5, -12.0, SIGNAL_Y)
	_railing_z(-5.5, -15.5, -12.0, SIGNAL_Y)

	# Barandillas y pilares de apoyo del desembarco exterior hacia Terraza del Dron (y = 6.0 -> 4.4).
	_railing_z(4.55, -16.9, -14.1, SIGNAL_Y)
	_railing_x(2.05, 4.55, -14.15, SIGNAL_Y)
	_box("dark_metal", Vector3(4.42, 5.2, -16.72), Vector3(0.22, 1.65, 0.22))
	_box("dark_metal", Vector3(4.42, 5.2, -14.28), Vector3(0.22, 1.65, 0.22))

	# Barandillas del pozo abierto de escalera en Planta Baja (y = 0.0).
	_railing_x(22.5, 36.0, -7.0, 0.0)
	_railing_z(22.5, -7.0, -5.9, 0.0)
	_railing_z(22.5, -3.1, -1.4, 0.0)
	_railing_z(22.5, 1.4, 7.4, 0.0)

	# Barandillas del pozo abierto de escalera en Planta Alta (y = 4.4).
	_railing_x(22.5, 32.5, -7.0, 4.4)
	_railing_z(22.5, -7.0, 7.4, 4.4)
	_railing_z(32.5, -7.0, -1.4, 4.4)
	_railing_z(32.5, 1.4, 3.4, 4.4)
	_railing_z(32.5, 6.2, 7.4, 4.4)
	_railing_x(22.5, 32.5, 7.4, 4.4)

	# Barandillas en el desembarco superior de RoofRamp dentro de la caseta (y = 8.8).
	_railing_x(22.5, 32.5, 2.05, 8.8)
	_railing_z(22.5, 2.05, 3.4, 8.8)
	_railing_z(22.5, 6.2, 7.4, 8.8)
	_railing_z(32.5, 2.05, 7.4, 8.8)

	# Cubierta de la caseta de azotea (y = 12.0).
	_box("roof", Vector3(27.5, 12.1, 4.75), Vector3(17.3, 0.22, 5.8))


## Estructura exterior brutalista del voladizo elevado: forjado grueso, vigas cajón,
## pórticos inclinados en V y pilastras estructurales ancladas al terreno real.
func _build_cantilever_structure() -> void:
	var soffit_y := SIGNAL_Y - 0.55
	# Cenefa gruesa de hormigón bajo el borde del voladizo (y = 4.95..6.05) + vierteaguas metálico.
	_box("wall", Vector3(-8.5, soffit_y, -29.15), Vector3(21.7, 1.05, 0.55))
	_box("wall", Vector3(-19.15, soffit_y, -20.5), Vector3(0.55, 1.05, 17.6))
	_box("wall", Vector3(2.15, soffit_y, -20.5), Vector3(0.55, 1.05, 17.6))
	# Cenefa modular con bisel y juntas: 3 piezas escaladas cubren el frente de 21.7 m.
	var fascia_transforms: Array[Transform3D] = []
	for fx in [-15.75, -8.5, -1.25]:
		fascia_transforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.8, 1.0, 1.0)),
			Vector3(fx, soffit_y - 0.525, -29.0)))
	_kit_batch(KIT_FASCIA, fascia_transforms)
	_box("dark_metal", Vector3(-8.5, SIGNAL_Y - 0.02, -29.38), Vector3(21.9, 0.14, 0.18), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(-19.38, SIGNAL_Y - 0.02, -20.5), Vector3(0.18, 0.14, 17.8), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(2.38, SIGNAL_Y - 0.02, -20.5), Vector3(0.18, 0.14, 17.8), Basis.IDENTITY, false)

	# Sub-forjado macizo + vigas cajón longitudinales y transversales bajo la losa del voladizo.
	_box("ceiling", Vector3(-8.5, SIGNAL_Y - 0.35, -20.5), Vector3(20.6, 0.45, 16.8), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(-8.5, soffit_y - 0.25, -26.8), Vector3(20.6, 0.55, 0.78), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(-8.5, soffit_y - 0.22, -20.5), Vector3(20.6, 0.48, 0.65), Basis.IDENTITY, false)
	for vx in [-16.8, -11.2, -5.8, -0.2]:
		_box("dark_metal", Vector3(vx, soffit_y - 0.22, -20.5), Vector3(0.65, 0.52, 16.8))

	# Tres pórticos delanteros en V del kit: la zapata y los brazos son visibles,
	# la colisión sigue siendo un volumen simple para no cambiar la física.
	var pier_transforms: Array[Transform3D] = []
	for px in [-16.8, -8.5, -0.2]:
		var ground_y := TerrainMap.height_at(px, -25.8)
		var foot_base := ground_y - 0.9
		var top_y := soffit_y - 0.15
		var foot_y := foot_base + 1.95
		var pier_h := maxf(2.0, top_y - foot_y)
		_collision_box(Vector3(px, foot_base + 0.95, -25.8), Vector3(2.45, 2.0, 2.55))
		_collision_box(Vector3(px, foot_y + pier_h * 0.5, -25.8), Vector3(2.3, pier_h, 2.7))
		pier_transforms.append(Transform3D(
			Basis.IDENTITY.scaled(Vector3(1.0, pier_h / 6.2, 1.0)),
			Vector3(px, foot_y, -25.8)))
	_kit_batch(KIT_PIER, pier_transforms)

	# Pilares traseros robustos de apoyo cerca del arranque del voladizo.
	for px in [-16.8, -1.4]:
		var ground_y := TerrainMap.height_at(px, -14.2)
		var foot_base := ground_y - 0.7
		var top_y := soffit_y - 0.1
		var pillar_h := maxf(2.0, top_y - (foot_base + 1.0))
		_box("wall", Vector3(px, foot_base + 0.65, -14.2), Vector3(1.9, 1.4, 1.9))
		_box("dark_metal", Vector3(px, foot_base + 1.0 + pillar_h * 0.5, -14.2),
			Vector3(0.84, pillar_h, 0.84))

	# Cimentación cerrada bajo Server/Living/Bath (-3.8..4.4) + pilastras estructurales exteriores.
	_box("wall", Vector3(-8.5, 0.3, 7.5), Vector3(21.2, 8.2, 0.42))
	_box("wall", Vector3(-8.5, 0.3, -7.0), Vector3(21.2, 8.2, 0.42))
	_box("wall", Vector3(-19.0, 0.3, 0.25), Vector3(0.42, 8.2, 14.5))
	# Cuatro esquinas del voladizo con pilastra achaflanada y pletinas (MultiMesh: 2 draws).
	var pilaster_transforms: Array[Transform3D] = []
	for px in [-19.05, 2.05]:
		for pz in [-29.05, -12.0]:
			pilaster_transforms.append(Transform3D(Basis.IDENTITY, Vector3(px, SIGNAL_Y, pz)))
	_kit_batch(KIT_PILASTER, pilaster_transforms)
	for pil in [
		Vector3(-19.05, 4.4, 7.5),
		Vector3(2.0, 2.2, -26.5), Vector3(19.0, 2.2, -26.5),
		Vector3(31.0, 2.2, -26.5), Vector3(31.0, 2.2, -12.0),
		Vector3(36.0, 4.4, -12.0), Vector3(36.0, 4.4, 7.5),
	]:
		var pil_h := 4.4 if pil.y > 7.0 else 8.8
		_box("wall", Vector3(pil.x, pil.y, pil.z), Vector3(0.48, pil_h, 0.48), Basis.IDENTITY, false)

	# Focos cálidos direccionales bajo el voladizo bañando pórticos en V y claro frontal.
	for lx in [-13.0, -4.0]:
		_box("light", Vector3(lx, soffit_y - 0.52, -26.0), Vector3(1.05, 0.12, 0.36), Basis.IDENTITY, false)
		_spot_light("CantileverSpot", Vector3(lx, soffit_y - 0.65, -26.0),
			Vector3(lx, 0.0, -26.8), 16.0, 58.0, 2.8, WARM_LIGHT, false)


func _build_stairs() -> void:
	# Rampas anchas (2.6 m) del núcleo central de escaleras.
	_make_ramp("StairsDown", Vector3(22.5, 0.0, -4.5), Vector3(32.5, -4.4, -4.5), 2.6)
	_make_ramp("StairsUp", Vector3(22.5, 0.0, 0.0), Vector3(32.5, 4.4, 0.0), 2.6)
	_make_ramp("RoofRamp", Vector3(32.5, 4.4, 4.8), Vector3(22.5, 8.8, 4.8), 2.6)

	# Rampa puente central desde Pasillo Principal (y=4.4) hacia el ala elevada (y=6.0).
	_make_ramp("SignalBridgeRamp", Vector3(-7.5, 4.4, -12.0), Vector3(-7.5, SIGNAL_Y, -15.5), 4.0)
	# Escalera exterior desde la puerta este de Sala de Señales (y=6.0) a Terraza del Dron (y=4.4).
	_make_ramp("TerraceRamp", Vector3(3.3, SIGNAL_Y, -16.9), Vector3(3.3, 4.4, -21.0), 2.4)
	# Rampa de azotea conectando cubierta trasera (y=8.8) con cubierta del voladizo (y=10.4).
	_make_ramp("RoofStepRamp", Vector3(-0.3, 8.8, -8.5), Vector3(-0.3, 10.4, -12.0), 2.4)


func _make_ramp(ramp_name: String, from: Vector3, to: Vector3, width: float) -> void:
	var direction := to - from
	var length := direction.length()
	var horiz_len := Vector2(direction.x, direction.z).length()
	var yaw := atan2(-direction.z, direction.x)
	var pitch := atan2(direction.y, horiz_len)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, pitch)

	var body := StaticBody3D.new()
	body.name = ramp_name
	body.add_to_group("base_ramp")
	var mesh := BoxMesh.new()
	mesh.size = Vector3(length, 0.22, width)
	# La cara superior coincide con la línea from→to; así el arranque queda a ras de suelo.
	# El eje local Y apunta arriba en cualquier orientación de la rampa.
	var surface_offset := Vector3(0.0, -mesh.size.y * 0.5, 0.0)
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = surface_offset
	visual.material_override = _materials["metal"]
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(visual)
	var shape := BoxShape3D.new()
	shape.size = mesh.size
	var collision := CollisionShape3D.new()
	collision.name = "Collision"
	collision.shape = shape
	collision.position = surface_offset
	body.add_child(collision)
	body.transform = Transform3D(basis, (from + to) * 0.5)
	add_child(body)
	var mid := (from + to) * 0.5
	for side_sign in [-1.0, 1.0]:
		var z_off: float = side_sign * width * 0.5
		_box("metal", mid + basis * Vector3(0.0, 0.9, z_off),
			Vector3(length, 0.08, 0.06), basis, false)
		_box("metal", mid + basis * Vector3(0.0, 0.48, z_off),
			Vector3(length, 0.04, 0.04), basis, false)
		var posts := maxi(3, int(ceil(length / 1.8)) + 1)
		for i in posts:
			var x_off := lerpf(-length * 0.46, length * 0.46, float(i) / float(posts - 1))
			_box("dark_metal", mid + basis * Vector3(x_off, 0.45, z_off),
				Vector3(0.06, 0.96, 0.06), basis, false)


func _railing_x(x0: float, x1: float, z: float, y: float) -> void:
	var length := absf(x1 - x0)
	if length < 0.1:
		return
	var cx := (x0 + x1) * 0.5
	_box("metal", Vector3(cx, y + 0.95, z), Vector3(length, 0.06, 0.06))
	_box("metal", Vector3(cx, y + 0.5, z), Vector3(length, 0.04, 0.04), Basis.IDENTITY, false)
	var posts := maxi(2, int(ceil(length / 2.8)) + 1)
	for i in posts:
		var px := lerpf(x0, x1, float(i) / float(posts - 1))
		_box("dark_metal", Vector3(px, y + 0.48, z), Vector3(0.06, 0.96, 0.06), Basis.IDENTITY, false)


func _railing_z(x: float, z0: float, z1: float, y: float) -> void:
	var length := absf(z1 - z0)
	if length < 0.1:
		return
	var cz := (z0 + z1) * 0.5
	_box("metal", Vector3(x, y + 0.95, cz), Vector3(0.06, 0.06, length))
	_box("metal", Vector3(x, y + 0.5, cz), Vector3(0.04, 0.04, length), Basis.IDENTITY, false)
	var posts := maxi(2, int(ceil(length / 2.8)) + 1)
	for i in posts:
		var pz := lerpf(z0, z1, float(i) / float(posts - 1))
		_box("dark_metal", Vector3(x, y + 0.48, pz), Vector3(0.06, 0.96, 0.06), Basis.IDENTITY, false)


func _build_roof() -> void:
	var signal_roof_y := SIGNAL_Y + WALL_HEIGHT + 0.2  # 10.4
	# Barandillas de la cubierta elevada del voladizo (y = 10.4).
	_railing_x(-19.0, 2.0, -29.0, signal_roof_y)
	_railing_z(-19.0, -29.0, -12.0, signal_roof_y)
	_railing_z(2.0, -29.0, -12.0, signal_roof_y)
	_railing_x(-19.0, -1.55, -12.0, signal_roof_y)
	_railing_x(0.95, 2.0, -12.0, signal_roof_y)

	# Barandillas del cuerpo trasero (y = 8.8).
	_railing_z(-19.0, -12.0, 7.5, 8.8)
	_railing_x(2.0, 19.0, -12.0, 8.8)
	_railing_x(-19.0, 19.0, 7.5, 8.8)
	_railing_x(19.0, 36.0, -12.0, 8.8)
	_railing_z(36.0, -12.0, 2.0, 8.8)

	# Barandilla perimetral de la Terraza del Dron (y = 4.4, sobre el garaje).
	_railing_x(2.2, 18.9, -26.4, 4.4)
	_railing_z(18.9, -26.4, -12.1, 4.4)
	_railing_x(19.0, 30.9, -26.4, 4.4)
	_railing_z(30.9, -26.4, -12.1, 4.4)

	# Plataforma H del dron sobre Terraza del Dron (x=10.5, z=-19.2, y=4.4).
	_box("dark_metal", Vector3(10.5, 4.42, -19.2), Vector3(8.2, 0.04, 8.2), Basis.IDENTITY, false)
	_box("warning", Vector3(10.5, 4.445, -23.0), Vector3(7.8, 0.02, 0.28), Basis.IDENTITY, false)
	_box("warning", Vector3(10.5, 4.445, -15.4), Vector3(7.8, 0.02, 0.28), Basis.IDENTITY, false)
	_box("warning", Vector3(6.7, 4.445, -19.2), Vector3(0.28, 0.02, 7.8), Basis.IDENTITY, false)
	_box("warning", Vector3(14.3, 4.445, -19.2), Vector3(0.28, 0.02, 7.8), Basis.IDENTITY, false)
	_box("paper", Vector3(9.1, 4.445, -19.2), Vector3(0.4, 0.02, 3.2), Basis.IDENTITY, false)
	_box("paper", Vector3(11.9, 4.445, -19.2), Vector3(0.4, 0.02, 3.2), Basis.IDENTITY, false)
	_box("paper", Vector3(10.5, 4.445, -19.2), Vector3(2.6, 0.02, 0.4), Basis.IDENTITY, false)
	var pad := Marker3D.new()
	pad.name = "DronePad"
	pad.position = Vector3(10.5, 4.45, -19.2)
	pad.add_to_group("drone_pad")
	add_child(pad)

	# Pretiles y remate de nieve/chapa en cornisas de azoteas (y = 10.4 y y = 8.8).
	_box("dark_metal", Vector3(-8.5, signal_roof_y + 0.08, -29.08), Vector3(21.5, 0.26, 0.34), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(-19.08, signal_roof_y + 0.08, -20.5), Vector3(0.34, 0.26, 17.3), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(2.08, signal_roof_y + 0.08, -20.5), Vector3(0.34, 0.26, 17.3), Basis.IDENTITY, false)
	_box("snow", Vector3(-8.5, signal_roof_y + 0.06, -20.5), Vector3(20.0, 0.12, 16.0), Basis.IDENTITY, false)

	# Parabólica icónica sobre la cubierta elevada de Sala de Señales (y = 10.4) + respiraderos.
	_box("metal", Vector3(-7.5, signal_roof_y + 0.2, -18.5), Vector3(2.0, 0.45, 2.0))
	_box("dark_metal", Vector3(-7.5, signal_roof_y + 1.45, -18.5), Vector3(0.6, 2.3, 0.6))
	_dish_transforms.append(Transform3D(Basis(Vector3.RIGHT, -0.55).scaled(Vector3(1.6, 1.6, 1.6)),
		Vector3(-7.5, signal_roof_y + 2.6, -18.5)))

	_box("dark_metal", Vector3(-13.0, 9.35, -2.0), Vector3(3.6, 1.1, 2.6))
	_box("dark_metal", Vector3(5.0, 9.3, 1.0), Vector3(2.8, 1.0, 2.8))
	_box("metal", Vector3(13.0, 11.8, -4.0), Vector3(0.32, 6.0, 0.32))
	_box("led_red", Vector3(13.0, 14.9, -4.0), Vector3(0.28, 0.28, 0.28), Basis.IDENTITY, false)


func _build_props() -> void:
	# --- PLANTA BAJA: GARAJE DEL SNOWCAT ---
	_build_snowcat(Vector3(10.5, 0.0, -16.8))
	_box("dark_metal", Vector3(10.5, 3.95, -26.5), Vector3(7.6, 0.35, 0.32))
	_box("warning", Vector3(6.2, 0.65, -26.9), Vector3(0.28, 1.3, 0.28))
	_box("warning", Vector3(14.8, 0.65, -26.9), Vector3(0.28, 1.3, 0.28))
	_box("light", Vector3(10.5, 4.05, -26.75), Vector3(1.4, 0.16, 0.16), Basis.IDENTITY, false)
	_zone_light(Vector3(10.5, 3.85, -28.0), 16.0, 1.7, WARM_LIGHT)
	_box("wood", Vector3(3.1, 0.5, -16.0), Vector3(1.4, 1.0, 5.2))
	_box("dark_metal", Vector3(2.25, 1.85, -16.0), Vector3(0.1, 1.2, 4.4))
	_box("metal", Vector3(3.3, 1.05, -9.5), Vector3(1.6, 2.1, 2.8))
	_note("GARAJE SNOWCAT", Vector3(10.5, 3.65, -26.25), 0.0)

	# --- PLANTA BAJA: VESTÍBULO DE ENTRADA ---
	_box("light", Vector3(25.0, 3.55, -26.75), Vector3(1.0, 0.16, 0.16), Basis.IDENTITY, false)
	_zone_light(Vector3(25.0, 3.4, -28.0), 13.0, 1.6, WARM_LIGHT)
	_box("wood", Vector3(21.0, 0.44, -23.5), Vector3(3.2, 0.88, 0.8))
	for i in 4:
		_box("metal", Vector3(30.2, 1.05, -24.5 + float(i) * 1.25), Vector3(0.75, 2.1, 1.0))
	var lockers := Node3D.new()
	lockers.name = "Lockers"
	lockers.position = Vector3(30.2, 1.05, -22.5)
	lockers.add_to_group("lockers")
	add_child(lockers)
	_box("dark_metal", Vector3(19.25, 1.9, -13.8), Vector3(0.1, 1.4, 2.6))
	_note("DIRECTORIO\nPLANTA 0: GARAJE / ALMACÉN\nPLANTA 1: SERVIDORES / DESCANSO\nPUENTE: CONTROL DE SEÑALES\nSÓTANO: BREAKER",
		Vector3(19.34, 2.0, -13.8), PI * 0.5)

	# --- PLANTA BAJA: ALMACÉN DE SUMINISTROS ---
	for i in 4:
		_box("metal", Vector3(2.9, 1.2, -4.8 + float(i) * 3.0), Vector3(1.0, 2.4, 2.4))
	for i in 3:
		_box("wood", Vector3(9.5 + float(i) * 1.6, 0.55, -5.6), Vector3(1.1, 1.1, 1.1))
	_box("wood", Vector3(10.3, 1.65, -5.6), Vector3(1.0, 1.1, 1.0))

	# --- PLANTA ALTA: PASILLO PRINCIPAL (38 m x 5 m) ---
	for bx in [-14.0, -4.5, 5.0, 14.5]:
		_box("dark_metal", Vector3(bx, 8.52, -9.5), Vector3(9.0, 0.14, 0.75), Basis.IDENTITY, false)
		_box("light", Vector3(bx, 8.43, -9.5), Vector3(1.6, 0.05, 0.24), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(0.0, 8.20, -11.82), Vector3(37.6, 0.12, 0.14), Basis.IDENTITY, false)
	# Zócalos en pasillo (respetando huecos de puertas y puente de señales).
	for seg in [[-18.9, -9.6], [-5.4, 6.5], [9.5, 18.9]]:
		var sx0 := float(seg[0])
		var sx1 := float(seg[1])
		_box("dark_metal", Vector3((sx0 + sx1) * 0.5, 4.48, -11.85),
			Vector3(sx1 - sx0, 0.16, 0.05), Basis.IDENTITY, false)
	for seg in [[-18.9, -13.9], [-11.1, 3.6], [6.4, 14.3], [16.7, 18.9]]:
		var sx0 := float(seg[0])
		var sx1 := float(seg[1])
		_box("dark_metal", Vector3((sx0 + sx1) * 0.5, 4.48, -7.15),
			Vector3(sx1 - sx0, 0.16, 0.05), Basis.IDENTITY, false)
	_box("metal", Vector3(-18.2, 5.5, -9.5), Vector3(0.9, 2.2, 3.4))
	_note("← SERVIDORES | ↑ PUENTE SEÑALES | DESCANSO / BAÑO →", Vector3(0.0, 7.1, -7.18), PI)

	# --- PLANTA ALTA: SALA DE SERVIDORES (CERRADA, 30 RACKS EN PASILLOS AMPLIOS) ---
	for row in 6:
		for col in 5:
			var sx := -16.5 + float(col) * 3.0
			var sz := -4.2 + float(row) * 2.1
			_box("dark_metal", Vector3(sx, 5.5, sz), Vector3(1.25, 2.25, 0.72))
			_box("led_green", Vector3(sx - 0.35, 6.25, sz + 0.38), Vector3(0.08, 0.08, 0.03), Basis.IDENTITY, false)
			_box("led_red", Vector3(sx + 0.35, 6.25, sz + 0.38), Vector3(0.08, 0.08, 0.03), Basis.IDENTITY, false)
			var marker := Marker3D.new()
			marker.name = "Server_%02d_%02d" % [row, col]
			marker.position = Vector3(sx, 4.4, sz)
			marker.add_to_group("server_placeholder")
			add_child(marker)
	_box("metal", Vector3(-10.5, 5.4, 6.7), Vector3(4.8, 2.0, 1.0))

	# --- PLANTA ALTA: ZONA DE DESCANSO & COCINA (REFUGIO CÁLIDO) ---
	_box("rug", Vector3(4.5, 4.42, 0.0), Vector3(6.0, 0.03, 4.8), Basis.IDENTITY, false)
	_box("wood", Vector3(-0.6, 4.85, -2.5), Vector3(2.0, 0.5, 3.6))
	_box("paper", Vector3(-0.6, 5.16, -2.5), Vector3(1.8, 0.14, 3.3))
	_box("wood", Vector3(-0.6, 6.05, -2.5), Vector3(2.0, 0.4, 3.6))
	_box("paper", Vector3(-0.6, 6.32, -2.5), Vector3(1.8, 0.14, 3.3))
	_box("wood", Vector3(4.5, 5.15, 0.0), Vector3(2.6, 0.12, 1.6))
	for lx in [-1.05, 1.05]:
		for lz in [-0.62, 0.62]:
			_box("dark_metal", Vector3(4.5 + lx, 4.75, 0.0 + lz), Vector3(0.09, 0.72, 0.09))
	for cx in [2.9, 6.1]:
		_box("wood", Vector3(cx, 4.85, 0.0), Vector3(0.68, 0.88, 0.68))
	_box("dark_metal", Vector3(4.5, 5.27, 0.0), Vector3(0.14, 0.14, 0.14), Basis.IDENTITY, false)
	_box("light", Vector3(4.5, 5.42, 0.0), Vector3(0.32, 0.20, 0.32), Basis.IDENTITY, false)
	_box("wood", Vector3(8.5, 4.9, 6.2), Vector3(6.0, 1.0, 1.3))
	_box("wood", Vector3(10.8, 4.9, 2.0), Vector3(1.3, 1.0, 6.6))
	_box("metal", Vector3(0.2, 5.45, 6.2), Vector3(1.3, 2.1, 1.2))

	# --- PLANTA ALTA: BAÑO ---
	_box("porcelain", Vector3(17.6, 4.85, 5.8), Vector3(1.3, 0.9, 1.3))
	_box("porcelain", Vector3(13.6, 4.9, 6.1), Vector3(1.6, 1.0, 1.1))
	_box("porcelain", Vector3(17.1, 4.75, -1.8), Vector3(2.6, 0.7, 2.8))
	_box("glass", Vector3(15.7, 5.6, -1.8), Vector3(0.05, 2.3, 2.8), Basis.IDENTITY, false)

	# --- SÓTANO: CUARTO DE ENERGÍA Y BREAKER ---
	_box("dark_metal", Vector3(10.5, -2.95, -11.55), Vector3(3.4, 2.1, 0.35))
	for i in 5:
		_box("warning", Vector3(9.3 + float(i) * 0.6, -3.45, -11.25), Vector3(0.26, 0.14, 0.12))
	_box("warning", Vector3(10.5, -1.8, -11.45), Vector3(1.8, 0.25, 0.1))
	var breaker := Node3D.new()
	breaker.name = "Breaker"
	breaker.position = Vector3(10.5, -3.9, -11.45)
	breaker.add_to_group("breaker")
	add_child(breaker)
	_note("BREAKER PRINCIPAL\nNO REARMAR CON CARGA", Vector3(10.5, -1.3, -11.35), 0.0)

	for gz in [-4.5, 2.5]:
		_box("dark_metal", Vector3(5.8, -3.4, gz), Vector3(3.6, 2.1, 2.0))
		_box("warning", Vector3(5.8, -4.35, gz), Vector3(4.0, 0.08, 2.4))
		_box("metal", Vector3(4.6, -1.85, gz), Vector3(0.38, 1.3, 0.38))

	for i in 3:
		_box("dark_metal", Vector3(6.2 + float(i) * 4.2, -3.0, 6.7), Vector3(2.4, 2.5, 0.85))
		_box("screen", Vector3(6.2 + float(i) * 4.2, -2.65, 6.22), Vector3(1.1, 0.55, 0.04), Basis.IDENTITY, false)

	_box("metal", Vector3(16.2, -3.3, -7.5), Vector3(2.4, 2.3, 3.8))


func _build_snowcat(pos: Vector3) -> void:
	var snowcat := SNOWCAT_SCENE.instantiate() as Snowcat
	snowcat.name = "Snowcat"
	# Ruedas y orugas se extienden bajo el origen; la suspensión sostiene el chasis.
	snowcat.position = pos + Vector3(0.0, 0.5, 0.0)
	add_child(snowcat)


## Detalle de Sala de Control de Señales elevada (y = 6.0): ventanal en voladizo,
## bancada de 4 estaciones, impresora matricial, mesa cálida central y vistas exteriores.
func _build_signal_room() -> void:
	var y := SIGNAL_Y
	var window := _signal_detail("SignalWindow", Vector3(-8.5, y + 2.4, -29.0))
	window.set_meta("width", BaseLayout.SIGNAL_WINDOW_WIDTH)

	# Tres módulos del kit (6 m cada uno) con parteluces, jambas y vidrio inclinado.
	for wx in [-14.5, -8.5, -2.5]:
		var win := _kit(KIT_WINDOW, Vector3(wx, y + 1.0, -28.95), Vector3(2.0, 1.0, 1.0))
		# El vidrio del GLB llega opaco: se sustituye por el vidrio alfa del juego para ver el claro.
		for child in win.get_children():
			if child is MeshInstance3D and String(child.name).contains("Glass"):
				var pane := child as MeshInstance3D
				pane.material_override = _materials["window_glass"]
				pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Zócalos perimetrales de Sala de Señales (sin cruzar el paso sur ni puerta este).
	_box("dark_metal", Vector3(-18.85, y + 0.08, -20.5), Vector3(0.06, 0.16, 16.8), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(1.85, y + 0.08, -22.9), Vector3(0.06, 0.16, 12.0), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(1.85, y + 0.08, -13.1), Vector3(0.06, 0.16, 2.0), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(-14.25, y + 0.08, -12.15), Vector3(9.3, 0.16, 0.06), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(-1.75, y + 0.08, -12.15), Vector3(7.3, 0.16, 0.06), Basis.IDENTITY, false)

	for bz in [-25.0, -21.0, -17.0]:
		_box("wall", Vector3(-8.5, y + 4.03, bz), Vector3(20.6, 0.34, 0.48), Basis.IDENTITY, false)
	for cx in [-13.5, -3.5]:
		_box("dark_metal", Vector3(cx, y + 3.79, -20.5), Vector3(0.85, 0.14, 15.6), Basis.IDENTITY, false)
		_box("light", Vector3(cx, y + 3.68, -23.0), Vector3(0.22, 0.08, 2.8), Basis.IDENTITY, false)
		_box("light", Vector3(cx, y + 3.68, -17.5), Vector3(0.22, 0.08, 2.8), Basis.IDENTITY, false)

	# Kit P2: bandeja, cables colgantes y luminaria bajo los focos de la sala.
	for tx in [-13.5, -8.5, -3.5]:
		_kit(KIT_TRAY, Vector3(tx, y + 3.85, -20.5), Vector3(1.4, 1.0, 1.0))
	for cx in [-11.0, -6.0]:
		_kit(KIT_CABLES, Vector3(cx, y + 3.22, -20.5), Vector3(1.4, 1.0, 1.0))
	_kit(KIT_LAMP, Vector3(-8.5, y + 3.35, -20.0))
	_kit(KIT_DOOR, Vector3(2.0, y, -15.5), Vector3.ONE, PI * 0.5)

	_spot_light("SignalTableSpot", Vector3(-8.5, y + 3.55, -20.0), Vector3(-8.5, y, -20.0),
		10.5, 56.0, 2.0, WARM_LIGHT, true)
	_spot_light("SignalConsoleSpot", Vector3(-8.5, y + 3.45, -25.8), Vector3(-8.5, y + 1.0, -28.0),
		13.0, 68.0, 2.2, WARM_LIGHT, false)

	# Bancada de 4 máquinas físicas frente al ventanal panorámico (y = 6.0 -> marcadores en 7.25).
	_add_panel(-15.5, y, -27.2, 0)
	_add_panel(-10.8, y, -27.9, 1)
	_add_panel(-5.8, y, -27.9, 2)
	_add_panel(-1.2, y, -27.2, 3)

	# Bancada corrida frente al ventanal: pantallas y teclados por estación.
	for px in [-15.4, -12.4, -9.4, -3.4, -0.4]:
		_box("dark_metal", Vector3(px, y + 0.72, -27.85), Vector3(2.5, 1.44, 0.82))
		_box("screen", Vector3(px - 0.35, y + 1.22, -27.40), Vector3(1.15, 0.52, 0.04), Basis.IDENTITY, false)
		_box("metal", Vector3(px + 0.65, y + 0.98, -27.39), Vector3(0.30, 0.12, 0.05), Basis.IDENTITY, false)

	# Bandejas de cables sobre la bancada (misma malla que las vigas, sin draws nuevos).
	for tz in [-25.5, -21.5, -17.5]:
		_box("dark_metal", Vector3(-8.5, y + 3.62, tz), Vector3(18.0, 0.10, 0.35), Basis.IDENTITY, false)

	_box("dark_metal", Vector3(-5.8, y + 0.6, -27.9), Vector3(2.4, 1.2, 0.78))
	_box("screen", Vector3(-6.1, y + 1.05, -27.49), Vector3(1.2, 0.58, 0.04), Basis.IDENTITY, false)
	_box("metal", Vector3(-4.65, y + 0.75, -27.65), Vector3(0.48, 0.36, 0.48), Basis.IDENTITY, false)

	# Estación de terminal de gestión (MainComputer) en flanco oeste.
	_box("dark_metal", Vector3(-16.0, y + 0.5, -18.5), Vector3(2.2, 1.0, 1.2))
	_box("dark_metal", Vector3(-16.0, y + 1.35, -18.78), Vector3(1.3, 0.78, 0.52))
	_box("screen", Vector3(-16.0, y + 1.35, -18.49), Vector3(0.96, 0.54, 0.04), Basis.IDENTITY, false)
	_signal_detail("MainComputerMarker", Vector3(-16.0, y + 1.25, -18.5))

	# Mesa cálida central con alfombra gastada, lámpara de bronce y mapas.
	_signal_detail("TarimaBaja", Vector3(-8.5, y + 0.02, -20.0))
	_box("rug", Vector3(-8.5, y + 0.015, -20.0), Vector3(7.8, 0.03, 5.0), Basis.IDENTITY, false)
	_box("wood", Vector3(-8.5, y + 0.78, -20.0), Vector3(4.0, 0.12, 1.8))
	for lx in [-1.65, 1.65]:
		for lz in [-0.7, 0.7]:
			_box("dark_metal", Vector3(-8.5 + lx, y + 0.38, -20.0 + lz), Vector3(0.1, 0.76, 0.1))
	_box("paper", Vector3(-8.6, y + 0.85, -19.95), Vector3(1.5, 0.02, 1.0), Basis(Vector3.UP, 0.12), false)
	_box("dark_metal", Vector3(-9.9, y + 1.08, -19.55), Vector3(0.18, 0.48, 0.18), Basis.IDENTITY, false)
	_box("light", Vector3(-9.9, y + 1.34, -19.55), Vector3(0.34, 0.18, 0.34), Basis.IDENTITY, false)
	_zone_light(Vector3(-9.9, y + 1.45, -19.55), 8.5, 0.7, WARM_LIGHT)
	for cx in [-9.6, -7.4]:
		_box("wood", Vector3(cx, y + 0.45, -18.4), Vector3(0.7, 0.9, 0.7))

	# Mesa de discos junto a Procesado (MesaDiscos: superficie en y=6.8 -> disco en 6.95).
	_signal_detail("MesaDiscos", Vector3(-2.8, y + 0.8, -20.5))
	_box("wood", Vector3(-2.8, y + 0.78, -20.5), Vector3(2.4, 0.12, 1.2))
	for dx in [-1.05, 1.05]:
		for dz in [-0.46, 0.46]:
			_box("dark_metal", Vector3(-2.8 + dx, y + 0.38, -20.5 + dz), Vector3(0.09, 0.76, 0.09))
	for i in 3:
		_box("metal", Vector3(-3.4 + float(i) * 0.65, y + 0.86, -20.5),
			Vector3(0.44, 0.03, 0.44), Basis.IDENTITY, false)

	# Impresora matricial física en el lado este junto a la puerta de terraza.
	var printer := _signal_detail("PrinterPlaceholder", Vector3(0.9, y + 0.8, -17.5))
	printer.add_to_group("printer_placeholder")
	_box("metal", Vector3(0.9, y + 0.4, -17.5), Vector3(1.2, 0.8, 1.0))
	_box("paper", Vector3(0.9, y + 1.02, -17.5), Vector3(0.8, 0.4, 0.65))
	_box("paper", Vector3(0.5, y + 0.82, -17.5), Vector3(0.34, 0.03, 0.52), Basis(Vector3.BACK, 0.35), false)
	_box("led_green", Vector3(0.52, y + 1.18, -17.2), Vector3(0.06, 0.06, 0.04), Basis.IDENTITY, false)
	_note("IMPRESORA MATRICIAL", Vector3(0.9, y + 1.5, -17.5), -PI * 0.5)

	# Tablones de notas y armarios en los laterales del muro sur.
	_box("wood", Vector3(-13.8, y + 2.0, -12.22), Vector3(2.8, 1.4, 0.08), Basis.IDENTITY, false)
	_box("paper", Vector3(-14.2, y + 2.1, -12.17), Vector3(0.7, 0.55, 0.02), Basis.IDENTITY, false)
	_box("paper", Vector3(-13.1, y + 1.9, -12.17), Vector3(0.65, 0.75, 0.02), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(-1.8, y + 1.1, -12.45), Vector3(4.0, 2.2, 0.75))
	_signal_detail("RadarPared", Vector3(-18.7, y + 2.0, -14.2))
	# Chasis de consolas, impresora y detalle de mesa del kit; el offset X compensa el export desde Blender.
	_kit(KIT_DETAIL, Vector3(-24.0, 0.0, 0.0))


func _signal_detail(detail_name: String, pos: Vector3) -> Marker3D:
	var marker := Marker3D.new()
	marker.name = detail_name
	marker.position = pos
	marker.add_to_group("signal_room_detail")
	add_child(marker)
	return marker


func _add_panel(px: float, floor_y: float, pz: float, index: int) -> void:
	var panel := Node3D.new()
	panel.name = "SignalPanel%d" % (index + 1)
	panel.position = Vector3(px, floor_y + 1.25, pz)
	panel.add_to_group("signal_panel")
	add_child(panel)


func _build_exterior() -> void:
	# Explanada gruesa de hormigón frente al garaje, vestíbulo y zona alternativa de entrega.
	_box("floor", Vector3(19.0, -1.0, -31.0), Vector3(34.0, 2.0, 9.0))
	_box("floor", Vector3(33.5, -1.0, -19.25), Vector3(5.0, 2.0, 14.5))
	_box("warning", Vector3(33.5, 0.025, -19.25), Vector3(3.8, 0.02, 5.2), Basis.IDENTITY, false)
	# Muros de contención exteriores de hormigón alrededor del sótano hasta y = 0.0.
	_box("wall", Vector3(2.0, -2.3, -2.25), Vector3(0.45, 4.8, 19.5))
	_box("wall", Vector3(19.0, -2.3, 7.5), Vector3(34.0, 4.8, 0.45))

	# Kit P4: 16 anclas lejanas + 24 cantos en lomas/ribera alimentan "RockOutcrops" (LOD1).
	var rock_rng := RandomNumberGenerator.new()
	rock_rng.seed = 198308
	var rock_anchors := [
		Vector2(0.0, -27.5), Vector2(-2.2, -13.5), Vector2(-23.0, -6.0), Vector2(4.0, 11.5),
		Vector2(-14.0, 13.0), Vector2(22.0, 12.5), Vector2(39.0, -3.0), Vector2(-26.0, -24.0),
		Vector2(18.0, -52.0), Vector2(-12.0, -68.0), Vector2(40.0, -88.0), Vector2(-38.0, -110.0),
		Vector2(6.0, -142.0), Vector2(-42.0, -175.0), Vector2(35.0, -185.0), Vector2(-80.0, -135.0),
		Vector2(-52.0, -48.0), Vector2(58.0, -58.0), Vector2(-95.0, -82.0), Vector2(88.0, -112.0),
		Vector2(-125.0, -165.0), Vector2(115.0, -155.0), Vector2(-65.0, -215.0), Vector2(72.0, -228.0),
	]
	var base_xz := Vector2(6.0, -14.0)
	var far_anchors := rock_anchors.duplicate()
	far_anchors.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.distance_squared_to(base_xz) > b.distance_squared_to(base_xz))
	for ra_variant in far_anchors.slice(0, 16):
		var ra: Vector2 = ra_variant
		var ry := TerrainMap.height_at(ra.x, ra.y)
		var s := rock_rng.randf_range(2.2, 4.2)
		var rb := Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU))
		_rock_transforms.append(Transform3D(rb.scaled(Vector3(s, s * 0.72, s * 0.9)),
			Vector3(ra.x, ry + s * 0.18, ra.y)))
	for i in 24:
		var rx := 0.0
		var rz := 0.0
		while true:
			rx = rock_rng.randf_range(-240.0, 240.0)
			rz = rock_rng.randf_range(-260.0, 80.0)
			if TerrainMap.road_factor(rx, rz) <= 0.06 and not (rx > -26.0 and rx < 44.0 and rz > -40.0 and rz < 18.0):
				break
		var ry := TerrainMap.height_at(rx, rz)
		var s := rock_rng.randf_range(1.8, 3.8)
		var rb := Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU))
		_rock_transforms.append(Transform3D(rb.scaled(Vector3(s, s * 0.75, s * 0.85)),
			Vector3(rx, ry + s * 0.16, rz)))

	# 9 rocas héroe LOD0 en los bordes del claro (nunca en el eje x ≈ -8.5 hacia el valle).
	var hero_slabs := [Vector2(-26.0, -24.0), Vector2(18.0, -52.0), Vector2(58.0, -58.0)]
	var hero_crags := [Vector2(40.0, -88.0), Vector2(-38.0, -110.0)]
	var hero_boulders := [Vector2(6.0, -142.0), Vector2(88.0, -112.0)]
	var hero_scree := [Vector2(-52.0, -48.0), Vector2(-95.0, -82.0)]
	var slab_t: Array = []
	var crag_t: Array = []
	var boulder_t: Array = []
	var scree_t: Array = []
	for p_variant in hero_slabs:
		var p: Vector2 = p_variant
		var s := rock_rng.randf_range(0.95, 1.25)
		var y := TerrainMap.height_at(p.x, p.y)
		var rb := Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU))
		slab_t.append(Transform3D(rb.scaled(Vector3.ONE * s), Vector3(p.x, y, p.y)))
		_collision_box(Vector3(p.x, y + 0.9 * s, p.y), Vector3(3.2, 2.2, 2.6) * s)
	for p_variant in hero_crags:
		var p: Vector2 = p_variant
		var s := rock_rng.randf_range(1.0, 1.3)
		var y := TerrainMap.height_at(p.x, p.y)
		var rb := Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU))
		crag_t.append(Transform3D(rb.scaled(Vector3.ONE * s), Vector3(p.x, y, p.y)))
		_collision_box(Vector3(p.x, y + 1.2 * s, p.y), Vector3(2.4, 3.0, 2.2) * s)
	for p_variant in hero_boulders:
		var p: Vector2 = p_variant
		var s := rock_rng.randf_range(0.9, 1.2)
		var y := TerrainMap.height_at(p.x, p.y)
		var rb := Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU))
		boulder_t.append(Transform3D(rb.scaled(Vector3.ONE * s), Vector3(p.x, y, p.y)))
		_collision_box(Vector3(p.x, y + 0.5 * s, p.y), Vector3(2.2, 1.2, 1.9) * s)
	for p_variant in hero_scree:
		var p: Vector2 = p_variant
		var s := rock_rng.randf_range(1.0, 1.3)
		var y := TerrainMap.height_at(p.x, p.y)
		var rb := Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU))
		scree_t.append(Transform3D(rb.scaled(Vector3.ONE * s), Vector3(p.x, y, p.y)))
	_kit_batch(KIT_ROCK_SLAB, slab_t, 0.0, 420.0, null, "LOD0")
	_kit_batch(KIT_ROCK_CRAG, crag_t, 0.0, 420.0, null, "LOD0")
	_kit_batch(KIT_ROCK_BOULDERS, boulder_t, 0.0, 420.0, null, "LOD0")
	_kit_batch(KIT_ROCK_SCREE, scree_t, 0.0, 420.0, null, "LOD0")

	# Eje de la pista principal: los props laterales se desplazan perpendicularmente
	# (-offset > 4.6 m => road_factor = 0) para no bloquear al snowcat.
	var road_pts := [
		Vector2(10.5, -33.0), Vector2(13.0, -64.0), Vector2(28.0, -104.0),
		Vector2(10.0, -148.0), Vector2(-36.0, -198.0), Vector2(-86.0, -258.0),
	]

	# 5 farolas del kit, en las ubicaciones de la pista y orientadas hacia el tramo cercano.
	var lamp_specs := [
		[0, 0.30, 5.2], [1, 0.12, 5.2], [1, 0.86, 5.2], [2, 0.58, 5.2], [3, 0.46, 5.2],
	]
	var lamp_t: Array = []
	for spec_variant in lamp_specs:
		var spec: Array = spec_variant
		var seg := int(spec[0])
		var p2 := _road_point(road_pts[seg], road_pts[seg + 1], float(spec[1]), float(spec[2]))
		var py := TerrainMap.height_at(p2.x, p2.y)
		var dir: Vector2 = (road_pts[seg + 1] - road_pts[seg]).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var yaw := atan2(-perp.x, -perp.y)
		lamp_t.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(p2.x, py + 0.35, p2.y)))
		_collision_box(Vector3(p2.x, py + 3.6, p2.y), Vector3(0.4, 7.2, 0.4))
	_kit_batch(KIT_ROAD_LAMP, lamp_t, 0.0, 520.0, null, "", 1)

	# Ventisqueros: 2 LOD0 junto al garaje/esquina norte y 3 LOD1 en curvas medias.
	var tongue_lod0 := [Vector2(4.0, -42.0), Vector2(-24.0, -34.0)]
	var tongue_lod1 := [Vector2(2.9, -50.7), Vector2(9.45, -85.9), Vector2(32.8, -123.9)]
	var tongue_t0: Array = []
	var tongue_t1: Array = []
	for p_variant in tongue_lod0:
		var p: Vector2 = p_variant
		tongue_t0.append(Transform3D(Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU)),
			Vector3(p.x, TerrainMap.height_at(p.x, p.y), p.y)))
	for p_variant in tongue_lod1:
		var p: Vector2 = p_variant
		tongue_t1.append(Transform3D(Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU)),
			Vector3(p.x, TerrainMap.height_at(p.x, p.y), p.y)))
	_kit_batch(KIT_SNOW_TONGUE, tongue_t0, 0.0, 260.0, null, "LOD0", 0)
	_kit_batch(KIT_SNOW_TONGUE, tongue_t1, 0.0, 420.0, null, "LOD1", 0)

	# Bancos de nieve contra pilares del voladizo y terraza de transformadores (LOD1 por presupuesto).
	var bank_positions := [Vector2(-22.0, -26.0), Vector2(48.0, -18.0)]
	var bank_t: Array = []
	for p_variant in bank_positions:
		var p: Vector2 = p_variant
		bank_t.append(Transform3D(Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU)),
			Vector3(p.x, TerrainMap.height_at(p.x, p.y), p.y)))
	_kit_batch(KIT_SNOW_BANK, bank_t, 0.0, 320.0, null, "LOD1", 0)

	# 4 bermas paralelas al borde de la pista entre z ≈ -45 y -180, sin pisar la rodada.
	var berm_specs := [[0, 0.50, 5.2, -1], [1, 0.50, 5.2, 1], [2, 0.50, 5.2, -1], [3, 0.40, 5.2, 1]]
	var berm_t: Array = []
	for spec_variant in berm_specs:
		var spec: Array = spec_variant
		var seg := int(spec[0])
		var p2 := _road_point(road_pts[seg], road_pts[seg + 1], float(spec[1]),
			float(spec[2]) * float(spec[3]))
		berm_t.append(Transform3D(Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU)),
			Vector3(p2.x, TerrainMap.height_at(p2.x, p2.y), p2.y)))
	_kit_batch(KIT_SNOW_BERM, berm_t, 0.0, 320.0, null, "LOD1", 0)

	# Troncos caídos en claros cercanos (65..180 m, pendiente suave, fuera de pista).
	var deadfall_lod0 := [Vector2(45.0, -95.0)]
	var deadfall_lod1 := [Vector2(-70.0, -60.0), Vector2(-55.0, -105.0)]
	var dead_t0: Array = []
	var dead_t1: Array = []
	for p_variant in deadfall_lod0:
		var p: Vector2 = p_variant
		dead_t0.append(Transform3D(Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU)),
			Vector3(p.x, TerrainMap.height_at(p.x, p.y), p.y)))
	for p_variant in deadfall_lod1:
		var p: Vector2 = p_variant
		dead_t1.append(Transform3D(Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU)),
			Vector3(p.x, TerrainMap.height_at(p.x, p.y), p.y)))
	_kit_batch(KIT_DEADFALL, dead_t0, 0.0, 260.0, null, "LOD0", 0)
	_kit_batch(KIT_DEADFALL, dead_t1, 0.0, 420.0, null, "LOD1", 0)

	# 6 estacas alternadas a ambos lados de la pista (8 -> 6 por presupuesto, sin colisión).
	var marker_specs := [
		[0, 0.40, 4.8, 1], [0, 0.85, 4.8, -1], [1, 0.30, 4.8, 1],
		[1, 0.80, 4.8, -1], [2, 0.35, 4.8, 1], [3, 0.55, 4.8, -1],
	]
	var marker_t: Array = []
	for spec_variant in marker_specs:
		var spec: Array = spec_variant
		var seg := int(spec[0])
		var p2 := _road_point(road_pts[seg], road_pts[seg + 1], float(spec[1]),
			float(spec[2]) * float(spec[3]))
		marker_t.append(Transform3D(Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU)),
			Vector3(p2.x, TerrainMap.height_at(p2.x, p2.y), p2.y)))
	_kit_batch(KIT_TRAIL_MARKER, marker_t, 0.0, 340.0, null, "", 0)

	# 2 mojones geodésicos junto al cruce y al desvío del claro de platos.
	var cairn_positions := [Vector2(-31.0, -202.2), Vector2(-81.4, -261.8)]
	var cairn_t: Array = []
	for p_variant in cairn_positions:
		var p: Vector2 = p_variant
		var y := TerrainMap.height_at(p.x, p.y)
		cairn_t.append(Transform3D(Basis(Vector3.UP, rock_rng.randf_range(0.0, TAU)), Vector3(p.x, y, p.y)))
		_collision_box(Vector3(p.x, y + 1.0, p.y), Vector3(1.1, 2.0, 1.1))
	_kit_batch(KIT_SURVEY_CAIRN, cairn_t, 0.0, 480.0, null, "")

	# 2 barreras en bordes de escarpe, fuera de pista y de los accesos a garaje/transformadores.
	var barrier_positions := [Vector2(-58.0, -72.0), Vector2(62.0, -78.0)]
	var barrier_t: Array = []
	for p_variant in barrier_positions:
		var p: Vector2 = p_variant
		var y := TerrainMap.height_at(p.x, p.y)
		var dir := (Vector2(p.x, p.y) - base_xz).normalized()
		var yaw := atan2(dir.x, dir.y)
		barrier_t.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, y, p.y)))
		_collision_box(Vector3(p.x, y + 0.65, p.y), Vector3(3.2, 1.3, 0.6), Basis(Vector3.UP, yaw))
	_kit_batch(KIT_HAZARD_BARRIER, barrier_t, 0.0, 380.0, null, "")

	# Bosque alpino en rodales: anillo cercano denso + parches hasta 1.8 km, con treeline y corredores.
	var grove_noise := FastNoiseLite.new()
	grove_noise.seed = 198344
	grove_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	grove_noise.frequency = 0.011
	var patch_noise := FastNoiseLite.new()
	patch_noise.seed = 198342
	patch_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	patch_noise.frequency = 0.0032
	var rng := RandomNumberGenerator.new()
	rng.seed = 198304
	var beacon_pos := _far_beacon_site()
	var beacon_xz := Vector2(beacon_pos.x, beacon_pos.z)
	var view_origin := Vector2(-8.5, -72.0)
	var placed := 0
	var near_placed := 0
	var attempts := 0
	# Tope 580: ~120 LOD0 cerca y el resto LOD1; deja margen bajo el límite de 600k tris
	# tras integrar el kit P4 (el test exige >= 400).
	while placed < 580 and attempts < 30000:
		attempts += 1
		# Se conserva el anillo cercano y los demás pinos se reparten en parches lejanos.
		var far_band := near_placed >= 120 or rng.randf() < 0.52
		var radius: float
		if far_band:
			radius = lerpf(450.0, 1800.0, pow(rng.randf(), 0.72))
		else:
			radius = lerpf(42.0, 450.0, pow(rng.randf(), 0.74))
		var angle := rng.randf_range(0.0, TAU)
		var tx := cos(angle) * radius
		var tz := -35.0 + sin(angle) * radius
		if TerrainMap.road_factor(tx, tz) > 0.05:
			continue
		if tx > -30.0 and tx < 52.0 and tz > -42.0 and tz < 20.0:
			continue
		# Claro nevado despejado delante del ventanal: sin pinos en el corredor de visión.
		if Vector2(tx + 8.5, tz + 72.0).length() < 95.0:
			continue
		var p2 := Vector2(tx, tz)
		if p2.distance_to(TerrainMap.PEAK_CENTER) < 35.0:
			continue
		# Corredores despejados: línea eléctrica, baliza lejana y acceso al portal norte.
		if tz > -1560.0 and tz < -80.0 and absf(tx - _power_line_x(tz)) < 24.0:
			continue
		if Geometry2D.get_closest_point_to_segment(p2, view_origin, beacon_xz).distance_to(p2) < 26.0:
			continue
		if Geometry2D.get_closest_point_to_segment(p2, view_origin, TerrainMap.GATE_POS).distance_to(p2) < 18.0:
			continue
		# Rodales orgánicos: dos escalas de ruido deben coincidir para dejar claros de nieve.
		var fine_density := 0.5 + 0.5 * grove_noise.get_noise_2d(tx, tz)
		var patch_density := 0.5 + 0.5 * patch_noise.get_noise_2d(tx, tz)
		if rng.randf() > lerpf(0.30, 0.98, minf(fine_density, patch_density)):
			continue
		var ty := TerrainMap.height_at(tx, tz)
		if ty > 62.0 or ty < -9.5:
			continue
		# Treeline: cumbres desnudas y laderas de más de ~30° sin pinos.
		if TerrainMap.normal_at(tx, tz).y < 0.86:
			continue
		var h := rng.randf_range(10.5, 27.0)
		var w := h * rng.randf_range(0.18, 0.25)
		var tree_yaw := rng.randf_range(0.0, TAU)
		var lean_x := rng.randf_range(-0.045, 0.045)
		var lean_z := rng.randf_range(-0.045, 0.045)
		var tree_basis := Basis(Vector3.UP, tree_yaw) * Basis(Vector3.RIGHT, lean_x) * Basis(Vector3.FORWARD, lean_z)
		var variant := rng.randi_range(0, PINE_SCENES.size() - 1)
		var lod := 0 if radius < PINE_LOD_DISTANCE else 1
		var s := h / float(PINE_HEIGHTS[variant]) * clampf(w / (h * 0.21), 0.9, 1.1)
		var pine_key := variant * 2 + lod
		if not _pine_transforms.has(pine_key):
			_pine_transforms[pine_key] = []
		_pine_transforms[pine_key].append(Transform3D(
			tree_basis.scaled(Vector3(s, s, s)), Vector3(tx, ty, tz)))
		placed += 1
		if not far_band:
			near_placed += 1

	# Domo radar y baliza roja en la cima real del pico norte (TerrainMap.PEAK_CENTER).
	var peak_xz := TerrainMap.PEAK_CENTER
	var peak_y := TerrainMap.height_at(peak_xz.x, peak_xz.y)
	var peak_pos := Vector3(peak_xz.x, peak_y, peak_xz.y)
	_box("wall", peak_pos + Vector3(0.0, 1.25, 0.0), Vector3(5.4, 4.5, 5.4), Basis.IDENTITY, false)
	_box("porcelain", peak_pos + Vector3(0.0, 5.2, 0.0), Vector3(4.2, 3.6, 4.2), Basis.IDENTITY, false)
	_box("led_red", peak_pos + Vector3(0.0, 7.6, 0.0), Vector3(1.05, 1.05, 1.05), Basis.IDENTITY, false)
	var peak_beacon := OmniLight3D.new()
	peak_beacon.position = peak_pos + Vector3(0.0, 8.0, 0.0)
	peak_beacon.light_color = Color(1.0, 0.12, 0.1)
	peak_beacon.light_energy = 5.0
	peak_beacon.omni_range = 28.0
	peak_beacon.shadow_enabled = false
	add_child(peak_beacon)

	# 24 platos satelitales en 5 sectores asimétricos (7/5/4/5/3) sobre el anillo de 250 m.
	# Se asientan con height_at: los claros nivelados siguen en el anillo uniforme, sin consecuencia funcional.
	var dish_sectors := [
		{"center": 18.0, "span": 64.0, "count": 7},
		{"center": 100.0, "span": 38.0, "count": 5},
		{"center": 172.0, "span": 30.0, "count": 4},
		{"center": 258.0, "span": 54.0, "count": 5},
		{"center": 320.0, "span": 28.0, "count": 3},
	]
	var dish_index := 0
	for sector_variant in dish_sectors:
		var sector: Dictionary = sector_variant
		var count := int(sector["count"])
		var center := float(sector["center"])
		var span := float(sector["span"])
		for i in count:
			var t := 0.5 if count == 1 else float(i) / float(count - 1)
			var angle := deg_to_rad(center + (t - 0.5) * span + float(i % 3 - 1) * 1.6)
			var radius := 250.0 + float((i + dish_index) % 3 - 1) * 7.0
			var px := cos(angle) * radius
			var pz := sin(angle) * radius
			var py := TerrainMap.height_at(px, pz)
			var dish := Marker3D.new()
			dish.name = "Dish%02d" % (dish_index + 1)
			dish.position = Vector3(px, py, pz)
			dish.add_to_group("satellite_dish")
			add_child(dish)
			_box("metal", Vector3(px, py + 0.15, pz), Vector3(1.2, 0.3, 1.2))
			_box("metal", Vector3(px, py + 1.65, pz), Vector3(0.28, 3.3, 0.28))
			_dish_transforms.append(Transform3D(Basis(Vector3(1.0, 0.0, 0.0), -0.55),
				Vector3(px, py + 3.25, pz)))
			dish_index += 1

	# 3 transformadores exteriores al noreste del vestíbulo.
	for i in 3:
		var tx := 42.0
		var tz := -21.0 + float(i) * 6.5
		var ty := TerrainMap.height_at(tx, tz)
		var transformer := Node3D.new()
		transformer.name = "Transformer%d" % (i + 1)
		transformer.position = Vector3(tx, ty, tz)
		transformer.add_to_group("transformer")
		add_child(transformer)
		_box("metal", Vector3(tx, ty + 0.2, tz), Vector3(3.0, 0.4, 2.2))
		_box("dark_metal", Vector3(tx, ty + 1.4, tz), Vector3(2.4, 2.2, 1.6))
		for fin in 4:
			_box("metal", Vector3(tx - 0.8 + float(fin) * 0.55, ty + 1.4, tz + 0.85),
				Vector3(0.35, 1.8, 0.1))
		_box("warning", Vector3(tx, ty + 2.2, tz + 0.82), Vector3(0.8, 0.4, 0.08))

	# 3 radares de coordenadas anclados al terreno.
	var radar_positions := [Vector2(-260.0, -260.0), Vector2(260.0, -260.0), Vector2(0.0, 300.0)]
	for i in 3:
		var r2: Vector2 = radar_positions[i]
		var rp := Vector3(r2.x, TerrainMap.height_at(r2.x, r2.y), r2.y)
		var radar := Node3D.new()
		radar.name = "CoordinateRadar%d" % (i + 1)
		radar.position = rp
		radar.add_to_group("coordinate_radar")
		add_child(radar)
		_box("metal", Vector3(rp.x, rp.y + 0.2, rp.z), Vector3(2.0, 0.4, 2.0))
		_box("metal", Vector3(rp.x, rp.y + 3.0, rp.z), Vector3(0.5, 6.0, 0.5))
		_box("dark_metal", Vector3(rp.x, rp.y + 6.0, rp.z), Vector3(2.6, 0.2, 2.6))

	# 4 turbinas eólicas en lomas altas.
	var turbine_positions := [Vector2(-560.0, -560.0), Vector2(560.0, -560.0),
		Vector2(-560.0, 560.0), Vector2(560.0, 560.0)]
	for i in 4:
		var t2: Vector2 = turbine_positions[i]
		var tp := Vector3(t2.x, TerrainMap.height_at(t2.x, t2.y), t2.y)
		var turbine := Node3D.new()
		turbine.name = "WindTurbine%d" % (i + 1)
		turbine.position = tp
		turbine.add_to_group("wind_turbine")
		add_child(turbine)
		_box("metal", Vector3(tp.x, tp.y + 9.0, tp.z), Vector3(1.2, 18.0, 1.2))
		_box("dark_metal", Vector3(tp.x, tp.y + 18.2, tp.z), Vector3(2.4, 1.0, 1.4))
		_box("metal", Vector3(tp.x, tp.y + 18.2, tp.z + 0.85), Vector3(0.65, 0.65, 0.7))
		for blade in 3:
			var blade_angle := TAU * float(blade) / 3.0
			var blade_basis := Basis(Vector3(0.0, 0.0, 1.0), blade_angle)
			_box("metal", Vector3(tp.x, tp.y + 18.2, tp.z + 1.0) + blade_basis * Vector3(0.0, 3.5, 0.0),
				Vector3(0.25, 7.0, 0.08), blade_basis)

	# Torre de radio principal en cota alta este.
	var tower_xz := TerrainMap.RADIO_TOWER_POS
	var tower_pos := Vector3(tower_xz.x, TerrainMap.height_at(tower_xz.x, tower_xz.y), tower_xz.y)
	var tower := Node3D.new()
	tower.name = "RadioTower"
	tower.position = tower_pos
	tower.add_to_group("radio_tower")
	add_child(tower)
	_box("wall", Vector3(tower_pos.x, tower_pos.y - 0.1, tower_pos.z), Vector3(2.4, 1.4, 2.4))
	_box("metal", Vector3(tower_pos.x, tower_pos.y + 15.0, tower_pos.z), Vector3(1.0, 30.0, 1.0))
	_box("metal", Vector3(tower_pos.x, tower_pos.y + 8.0, tower_pos.z + 1.2), Vector3(0.15, 16.0, 0.15))
	_box("metal", Vector3(tower_pos.x, tower_pos.y + 6.0, tower_pos.z + 0.6), Vector3(0.2, 0.2, 1.3), Basis.IDENTITY, false)
	_box("metal", Vector3(tower_pos.x, tower_pos.y + 13.0, tower_pos.z + 0.6), Vector3(0.2, 0.2, 1.3), Basis.IDENTITY, false)
	_box("metal", Vector3(tower_pos.x, tower_pos.y + 22.0, tower_pos.z - 1.0), Vector3(0.15, 12.0, 0.15))
	_box("metal", Vector3(tower_pos.x, tower_pos.y + 17.0, tower_pos.z - 0.5), Vector3(0.2, 0.2, 1.1), Basis.IDENTITY, false)
	_box("metal", Vector3(tower_pos.x, tower_pos.y + 26.0, tower_pos.z - 0.5), Vector3(0.2, 0.2, 1.1), Basis.IDENTITY, false)
	_box("led_red", Vector3(tower_pos.x, tower_pos.y + 30.4, tower_pos.z), Vector3(0.5, 0.5, 0.5), Basis.IDENTITY, false)
	var tower_light := OmniLight3D.new()
	tower_light.position = Vector3(tower_pos.x, tower_pos.y + 30.4, tower_pos.z)
	tower_light.light_color = Color(1.0, 0.1, 0.08)
	tower_light.light_energy = 3.0
	tower_light.omni_range = 12.0
	tower_light.shadow_enabled = false
	add_child(tower_light)

	# Iluminación exterior del claro y transformadores.
	_zone_light(Vector3(42.0, 4.0, -14.5), 15.0, 1.5, WARM_LIGHT)
	_zone_light(Vector3(18.0, 6.0, -33.0), 22.0, 1.6, COOL_LIGHT)


## Columna vertebral del valle: 15 postes, 3 repetidores y una baliza lejana sobre el eje -Z.
## Todo entra en los batches MultiMesh ya existentes; solo la bombilla añade un draw.
func _build_valley_spine() -> void:
	_build_power_line()
	var relay_distances := [450.0, 900.0, 1500.0]
	for i in relay_distances.size():
		var z: float = relay_distances[i]
		_build_power_relay(i, z)
	_build_far_beacon()


## Flanco este del corredor: fuera del eje de visión del ventanal (x=-8.5), del claro de 95 m
## centrado en (-8.5,-72) y de la pista del Snowcat.
func _power_line_x(z: float) -> float:
	var x := 52.0 + 8.0 * sin(z * 0.004)
	if z > -180.0:
		x = lerpf(88.0, x, clampf((-z - 100.0) / 80.0, 0.0, 1.0))
	return x


func _wire_between(a: Vector3, b: Vector3) -> void:
	var direction := b - a
	var horiz := Vector2(direction.x, direction.z).length()
	if horiz < 0.01:
		return
	var basis := Basis(Vector3.UP, atan2(-direction.z, direction.x)) \
		* Basis(Vector3.BACK, atan2(direction.y, horiz))
	_box("dark_metal", (a + b) * 0.5, Vector3(direction.length(), 0.055, 0.055), basis, false)


func _build_power_line() -> void:
	# 15 postes tipo H a 100 m: de z=-100 a z=-1500. Sin colisión (el snowcat no tropieza con cables).
	for i in 15:
		var z := -100.0 - float(i) * 100.0
		var x := _power_line_x(z)
		var gy := TerrainMap.height_at(x, z)
		for leg in [-1.0, 1.0]:
			_box("wood", Vector3(x + leg * 0.95, gy + 3.35, z),
				Vector3(0.32, 8.5, 0.32), Basis.IDENTITY, false)
		_box("dark_metal", Vector3(x, gy + 7.35, z), Vector3(2.7, 0.26, 0.3), Basis.IDENTITY, false)
		for leg in [-1.0, 1.0]:
			_box("porcelain", Vector3(x + leg * 0.95, gy + 7.72, z),
				Vector3(0.18, 0.5, 0.18), Basis.IDENTITY, false)
		var pole := Marker3D.new()
		pole.name = "PowerPole%02d" % (i + 1)
		pole.position = Vector3(x, gy, z)
		pole.add_to_group("power_line")
		add_child(pole)
	# Dos hilos por vano enlazan los postes y hacen legible la línea desde el ventanal.
	for i in 14:
		var z0 := -100.0 - float(i) * 100.0
		var z1 := z0 - 100.0
		var x0 := _power_line_x(z0)
		var x1 := _power_line_x(z1)
		var y0 := TerrainMap.height_at(x0, z0) + 7.6
		var y1 := TerrainMap.height_at(x1, z1) + 7.6
		for leg in [-1.0, 1.0]:
			_wire_between(Vector3(x0 + leg * 0.95, y0, z0),
				Vector3(x1 + leg * 0.95, y1, z1))


## Repetidores visuales: NO entran en el grupo "transformer" (main.gd los cablea a PowerSystem).
func _build_power_relay(index: int, z: float) -> void:
	var x := _power_line_x(z) + 6.0
	var gy := TerrainMap.height_at(x, z)
	_box("wall", Vector3(x, gy + 0.25, z), Vector3(4.6, 0.5, 4.0), Basis.IDENTITY, false)
	_box("wall", Vector3(x, gy + 1.9, z), Vector3(4.0, 3.0, 3.4), Basis.IDENTITY, false)
	_box("roof", Vector3(x, gy + 3.55, z), Vector3(4.6, 0.3, 4.0), Basis.IDENTITY, false)
	_box("dark_metal", Vector3(x, gy + 1.5, z - 1.75), Vector3(1.2, 2.2, 0.12), Basis.IDENTITY, false)
	_box("warning", Vector3(x, gy + 2.75, z - 1.78), Vector3(1.6, 0.22, 0.1), Basis.IDENTITY, false)
	_box("light", Vector3(x, gy + 2.5, z - 1.85), Vector3(0.7, 0.16, 0.1), Basis.IDENTITY, false)
	_collision_box(Vector3(x, gy + 1.9, z), Vector3(4.0, 3.0, 3.4))
	_zone_light(Vector3(x, gy + 3.0, z - 2.5), 14.0, 0.55, WARM_LIGHT)
	var relay := Marker3D.new()
	relay.name = "PowerRelay%d" % (index + 1)
	relay.position = Vector3(x, gy, z)
	relay.add_to_group("power_relay")
	add_child(relay)


## Cresta lejana entre 1600 y 1800 m: se elige el punto más alto del muestreo determinista.
func _far_beacon_site() -> Vector3:
	var best := Vector3(6.0, TerrainMap.height_at(6.0, -1700.0), -1700.0)
	for z_variant in [-1600.0, -1650.0, -1700.0, -1750.0, -1800.0]:
		var z: float = z_variant
		for x_variant in [-60.0, -30.0, 0.0, 30.0, 60.0]:
			var x: float = x_variant
			var y := TerrainMap.height_at(x, z)
			if y > best.y:
				best = Vector3(x, y, z)
	return best


func _build_far_beacon() -> void:
	var site := _far_beacon_site()
	var bx := site.x
	var by := site.y
	var bz := site.z
	var rng := RandomNumberGenerator.new()
	rng.seed = 198344
	for r in 3:
		var rb := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) \
			* Basis(Vector3.RIGHT, rng.randf_range(-0.16, 0.16))
		var s := 1.0 - float(r) * 0.22
		_box("rock", Vector3(bx + rng.randf_range(-2.0, 2.0),
				by + 1.2 + float(r) * 0.9, bz + rng.randf_range(-2.0, 2.0)),
			Vector3(9.0 * s, 3.2, 7.0 * s), rb, false)
	_box("dark_metal", Vector3(bx, by + 10.0, bz), Vector3(0.7, 18.0, 0.7), Basis.IDENTITY, false)
	_box("metal", Vector3(bx, by + 18.2, bz), Vector3(4.2, 0.24, 0.3), Basis.IDENTITY, false)
	_box("porcelain", Vector3(bx, by + 19.4, bz), Vector3(1.5, 1.6, 1.5), Basis.IDENTITY, false)

	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.55
	bulb_mesh.height = 1.1
	bulb_mesh.radial_segments = 8
	bulb_mesh.rings = 5
	_far_beacon_mat = _material(Color(0.85, 0.08, 0.08), 0.0, 0.4,
		Color(1.0, 0.12, 0.1), 2.8)
	var bulb := MeshInstance3D.new()
	bulb.name = "FarBeaconBulb"
	bulb.mesh = bulb_mesh
	bulb.material_override = _far_beacon_mat
	bulb.position = Vector3(bx, by + 20.8, bz)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bulb)

	_far_beacon_light = OmniLight3D.new()
	_far_beacon_light.name = "FarBeaconLight"
	_far_beacon_light.position = bulb.position
	_far_beacon_light.light_color = Color(1.0, 0.1, 0.08)
	_far_beacon_light.light_energy = 2.8
	_far_beacon_light.omni_range = 28.0
	_far_beacon_light.shadow_enabled = false
	add_child(_far_beacon_light)
	var marker := Marker3D.new()
	marker.name = "FarBeacon"
	marker.position = site
	marker.add_to_group("far_beacon")
	add_child(marker)


func _build_lights() -> void:
	pass


func _flush_batches() -> void:
	for key_variant in _box_batches.keys():
		var key := String(key_variant)
		var transforms: Array = _box_batches[key]
		if transforms.is_empty():
			continue
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = mesh
		multimesh.instance_count = transforms.size()
		# El eje -Z llega a 1.8 km: el AABB por defecto recortaba los postes y repetidores lejanos.
		multimesh.custom_aabb = AABB(Vector3(-1100.0, -40.0, -1900.0), Vector3(2200.0, 440.0, 3000.0))
		for i in transforms.size():
			multimesh.set_instance_transform(i, transforms[i])
		var instance := MultiMeshInstance3D.new()
		instance.name = "Batch_" + key
		instance.multimesh = multimesh
		instance.material_override = _materials[key]
		var cast := (key == "wall" or key == "dark_metal" or key == "rock")
		instance.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		add_child(instance)

	_build_rock_outcrops()
	for variant in PINE_SCENES.size():
		for lod in 2:
			var bucket: Array = _pine_transforms[variant * 2 + lod]
			if bucket.is_empty():
				continue
			_kit_batch(PINE_SCENES[variant], bucket,
				0.0 if lod == 0 else PINE_LOD_DISTANCE,
				PINE_LOD_DISTANCE if lod == 0 else 2200.0,
				_materials["pine_vc"] as Material,
				"LOD0" if lod == 0 else "LOD1")

	if not _dish_transforms.is_empty():
		var dish_mesh := CylinderMesh.new()
		dish_mesh.top_radius = 2.0
		dish_mesh.bottom_radius = 0.2
		dish_mesh.height = 0.3
		dish_mesh.radial_segments = 12
		var dish_multimesh := MultiMesh.new()
		dish_multimesh.transform_format = MultiMesh.TRANSFORM_3D
		dish_multimesh.mesh = dish_mesh
		dish_multimesh.instance_count = _dish_transforms.size()
		dish_multimesh.custom_aabb = AABB(Vector3(-400.0, -40.0, -400.0), Vector3(800.0, 180.0, 800.0))
		for i in _dish_transforms.size():
			dish_multimesh.set_instance_transform(i, _dish_transforms[i])
		var dish_instance := MultiMeshInstance3D.new()
		dish_instance.name = "SatelliteDishMesh"
		dish_instance.multimesh = dish_multimesh
		dish_instance.material_override = _materials["metal"]
		dish_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(dish_instance)


func _flush_trunk_batch(batch_name: String, transforms: Array[Transform3D]) -> void:
	if transforms.is_empty():
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.38
	mesh.bottom_radius = 0.88
	mesh.height = 1.0
	mesh.radial_segments = 6
	mesh.rings = 0
	mesh.cap_top = false
	mesh.cap_bottom = false
	_flush_custom_batch(batch_name, mesh, transforms, "wood", true)


func _flush_custom_batch(batch_name: String, mesh: Mesh, transforms: Array[Transform3D],
		mat_key: String, cast_shadow: bool) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	mm.custom_aabb = AABB(Vector3(-600.0, -40.0, -600.0), Vector3(1200.0, 240.0, 1200.0))
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var inst := MultiMeshInstance3D.new()
	inst.name = batch_name
	inst.multimesh = mm
	inst.material_override = _materials[mat_key]
	inst.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	if batch_name == "RockOutcrops" or batch_name == "TreeSnowCaps":
		inst.visibility_range_end = 560.0
		inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(inst)


## "RockOutcrops" exigido por smoke.gd: 40 escombros LOD1 del GLB, con sus 2 materiales PBR.
func _build_rock_outcrops() -> void:
	if _rock_transforms.is_empty():
		return
	var mesh := _kit_mesh(KIT_ROCK_SCREE, "LOD1")
	if mesh == null:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = _rock_transforms.size()
	mm.custom_aabb = AABB(Vector3(-1200.0, -40.0, -1900.0), Vector3(2400.0, 440.0, 3000.0))
	for i in _rock_transforms.size():
		mm.set_instance_transform(i, _rock_transforms[i])
	var inst := MultiMeshInstance3D.new()
	inst.name = "RockOutcrops"
	inst.multimesh = mm
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	inst.visibility_range_end = 560.0
	inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(inst)


func _make_pine_bough_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var apex := Vector3(0.0, 0.50, 0.0)
	var center_bot := Vector3(0.0, -0.18, 0.0)
	var points := 10
	var rim: Array[Vector3] = []
	for i in points:
		var angle := TAU * float(i) / float(points) + float(i % 2) * 0.08
		var is_tip := (i % 2 == 0)
		var r := 1.08 if is_tip else 0.42
		var y := -0.52 if is_tip else -0.22
		rim.append(Vector3(cos(angle) * r, y, sin(angle) * r))
	for i in points:
		var a: Vector3 = rim[i]
		var b: Vector3 = rim[(i + 1) % points]
		_append_tri_cw(verts, norms, apex, a, b)
		_append_tri_cw(verts, norms, center_bot, b, a)
	return _build_array_mesh(verts, norms)


func _make_pine_snow_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var apex := Vector3(0.0, 0.54, 0.0)
	var points := 10
	var rim: Array[Vector3] = []
	for i in points:
		var angle := TAU * float(i) / float(points) + float(i % 2) * 0.08
		var is_tip := (i % 2 == 0)
		var r := 0.96 if is_tip else 0.36
		var y := -0.40 if is_tip else -0.18
		rim.append(Vector3(cos(angle) * r, y, sin(angle) * r))
	for i in points:
		var a: Vector3 = rim[i]
		var b: Vector3 = rim[(i + 1) % points]
		_append_tri_cw(verts, norms, apex, a, b)
	return _build_array_mesh(verts, norms)


func _append_outward_tri(verts: PackedVector3Array, norms: PackedVector3Array,
		a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (c - a).cross(b - a).normalized()
	if n.length_squared() < 0.0001:
		return
	var centroid := (a + b + c) * 0.333333
	if n.dot(centroid) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	verts.append(a)
	verts.append(b)
	verts.append(c)
	norms.append(n)
	norms.append(n)
	norms.append(n)


func _append_tri_cw(verts: PackedVector3Array, norms: PackedVector3Array,
		a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (c - a).cross(b - a).normalized()
	if n.length_squared() < 0.0001:
		return
	verts.append(a)
	verts.append(b)
	verts.append(c)
	norms.append(n)
	norms.append(n)
	norms.append(n)


func _build_array_mesh(verts: PackedVector3Array, norms: PackedVector3Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Malla de un LOD concreto de un .glb del kit (los hijos son MeshInstance3D por LOD).
func _kit_mesh(scene: PackedScene, suffix: String) -> ArrayMesh:
	var template := scene.instantiate()
	var found: ArrayMesh = null
	for child in template.get_children():
		if child is MeshInstance3D and String(child.name).contains(suffix):
			found = (child as MeshInstance3D).mesh as ArrayMesh
			break
	template.free()
	return found


## Punto desplazado perpendicularmente respecto a un tramo de la pista principal.
func _road_point(a: Vector2, b: Vector2, t: float, offset: float) -> Vector2:
	var dir := (b - a).normalized()
	return a.lerp(b, t) + Vector2(-dir.y, dir.x) * offset


## Piezas del kit: capa visual sobre la geometría placeholder, sin colisión propia.
func _kit(scene: PackedScene, pos: Vector3, scale := Vector3.ONE, yaw := 0.0) -> Node3D:
	if _kit_root == null:
		_kit_root = Node3D.new()
		_kit_root.name = "SignalWingKit"
		add_child(_kit_root)
	var inst := scene.instantiate()
	inst.position = pos
	inst.scale = scale
	inst.rotation.y = yaw
	_kit_root.add_child(inst)
	return inst


## Igual que _kit pero con un MultiMesh por malla: N copias cuestan 1 draw por material.
func _kit_batch(scene: PackedScene, transforms: Array,
		vis_begin := 0.0, vis_end := 0.0, mat_override: Material = null,
		mesh_suffix := "", cast_shadow_override := -1) -> void:
	if transforms.is_empty():
		return
	if _kit_root == null:
		_kit_root = Node3D.new()
		_kit_root.name = "SignalWingKit"
		add_child(_kit_root)
	var template := scene.instantiate()
	for child in template.get_children():
		if not child is MeshInstance3D:
			continue
		var src := child as MeshInstance3D
		if mesh_suffix != "" and not src.name.contains(mesh_suffix):
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = src.mesh
		mm.instance_count = transforms.size()
		mm.custom_aabb = AABB(Vector3(-1200.0, -40.0, -1900.0), Vector3(2400.0, 440.0, 3000.0))
		for i in transforms.size():
			mm.set_instance_transform(i, transforms[i] * src.transform)
		var inst := MultiMeshInstance3D.new()
		inst.name = "%s_batch" % src.name
		inst.multimesh = mm
		inst.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if cast_shadow_override == 0
			else GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow_override == 1
			else src.cast_shadow)
		if vis_begin > 0.0:
			inst.visibility_range_begin = vis_begin
		if vis_end > 0.0:
			inst.visibility_range_end = vis_end
			inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if mat_override != null:
			inst.material_override = mat_override
		_kit_root.add_child(inst)
	template.free()


func _collision_box(center: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.transform = Transform3D(basis, center)
	_collision.add_child(collision)


func _box(material_key: String, center: Vector3, size: Vector3,
		basis := Basis.IDENTITY, collide := true) -> void:
	if not _box_batches.has(material_key):
		_box_batches[material_key] = []
	var transforms: Array = _box_batches[material_key]
	transforms.append(Transform3D(basis.scaled(size), center))
	_box_batches[material_key] = transforms
	if collide:
		var shape := BoxShape3D.new()
		shape.size = size
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.transform = Transform3D(basis, center)
		_collision.add_child(collision)


func _zone(id: StringName, _label: String, pos: Vector3, range_value: float,
		light_color := NEUTRAL_LIGHT, light_energy := 1.5) -> void:
	if zones.has(id):
		return
	var marker := Marker3D.new()
	marker.name = "Zone_" + String(id)
	marker.position = pos
	marker.add_to_group("base_zone")
	add_child(marker)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.position = Vector3(0.0, 3.2, 0.0)
	light.light_color = light_color
	light.light_energy = light_energy
	light.omni_range = clampf(range_value * 0.85, 8.0, 30.0)
	light.shadow_enabled = false
	marker.add_child(light)
	zones[id] = marker


func _zone_light(pos: Vector3, range_value: float, energy := 1.4,
		color := NEUTRAL_LIGHT) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = clampf(range_value, 6.0, 30.0)
	light.shadow_enabled = false
	light.add_to_group("base_light")
	add_child(light)


func _spot_light(spot_name: String, pos: Vector3, target: Vector3, range_value: float,
		angle_deg: float, energy: float, color: Color, shadows := false) -> void:
	var spot := SpotLight3D.new()
	spot.name = spot_name
	spot.light_color = color
	spot.light_energy = energy
	spot.spot_range = range_value
	spot.spot_angle = angle_deg
	spot.spot_attenuation = 1.15
	spot.shadow_enabled = shadows
	spot.shadow_blur = 1.6
	spot.add_to_group("base_light")
	var dir := target - pos
	if dir.length_squared() > 0.001:
		var n_dir := dir.normalized()
		var up := Vector3.UP if absf(n_dir.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
		spot.transform = Transform3D(Basis.looking_at(n_dir, up), pos)
	else:
		spot.position = pos
	add_child(spot)


func _build_wear_decals() -> void:
	var grime_tex := _make_grime_texture()
	var specs := [
		{"pos": Vector3(10.5, 0.01, -24.8), "size": Vector3(5.6, 0.6, 4.2), "col": Color(0.08, 0.09, 0.11), "mix": 0.65},
		{"pos": Vector3(10.5, 0.01, -16.8), "size": Vector3(4.2, 0.6, 6.2), "col": Color(0.07, 0.07, 0.08), "mix": 0.60},
		{"pos": Vector3(25.0, 0.01, -24.8), "size": Vector3(3.4, 0.6, 3.2), "col": Color(0.10, 0.11, 0.14), "mix": 0.55},
		{"pos": Vector3(-8.5, SIGNAL_Y + 0.01, -26.2), "size": Vector3(14.0, 0.6, 2.8), "col": Color(0.05, 0.05, 0.06), "mix": 0.42},
		{"pos": Vector3(0.6, SIGNAL_Y + 0.01, -17.5), "size": Vector3(2.4, 0.6, 2.4), "col": Color(0.08, 0.07, 0.06), "mix": 0.45},
		{"pos": Vector3(-13.5, 4.41, -9.5), "size": Vector3(8.0, 0.6, 3.8), "col": Color(0.06, 0.07, 0.08), "mix": 0.48},
		{"pos": Vector3(5.0, 4.41, -9.5), "size": Vector3(8.5, 0.6, 3.8), "col": Color(0.06, 0.07, 0.08), "mix": 0.45},
		{"pos": Vector3(5.8, -4.39, -4.5), "size": Vector3(4.8, 0.6, 3.4), "col": Color(0.04, 0.04, 0.05), "mix": 0.72},
		{"pos": Vector3(5.8, -4.39, 2.5), "size": Vector3(4.8, 0.6, 3.4), "col": Color(0.04, 0.04, 0.05), "mix": 0.72},
		{"pos": Vector3(10.5, 4.46, -19.2), "size": Vector3(8.6, 0.6, 8.6), "col": Color(0.09, 0.10, 0.12), "mix": 0.50},
	]
	for i in specs.size():
		var spec: Dictionary = specs[i]
		var decal := Decal.new()
		decal.name = "WearDecal%02d" % i
		decal.position = spec["pos"]
		decal.size = spec["size"]
		decal.texture_albedo = grime_tex
		decal.modulate = spec["col"]
		decal.albedo_mix = float(spec["mix"])
		decal.upper_fade = 0.28
		decal.lower_fade = 0.28
		add_child(decal)


func _make_grime_texture() -> ImageTexture:
	var res := 64
	var img := Image.create(res, res, false, Image.FORMAT_RGBA8)
	var n := FastNoiseLite.new()
	n.seed = 198399
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.frequency = 0.09
	for y in res:
		for x in res:
			var u := (float(x) + 0.5) / float(res) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(res) * 2.0 - 1.0
			var radial := clampf(1.0 - sqrt(u * u + v * v), 0.0, 1.0)
			var blotch := clampf(0.5 + 0.5 * n.get_noise_2d(float(x), float(y)), 0.0, 1.0)
			var alpha := radial * radial * (0.35 + 0.65 * blotch)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


func _note(text: String, pos: Vector3, yaw := 0.0) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 34
	label.pixel_size = 0.0055
	label.modulate = Color(0.92, 0.88, 0.76)
	label.outline_size = 6
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.88)
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.double_sided = true
	label.rotation = Vector3(0.0, yaw, 0.0)
	label.position = pos
	add_child(label)
