extends SceneTree

const OUT_DIR := "C:/Users/ibane/AppData/Local/Temp/kenoma_shots/"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	var main := packed.instantiate()
	root.add_child(main)
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.far = 6000.0
	cam.current = true
	root.add_child(cam)
	for i in 3:
		await process_frame
	await _shot(cam, "01_exterior_frente", Vector3(-8.5, 14.0, -95.0), Vector3(-8.5, 6.0, -25.0))
	await _shot(cam, "02_desde_ventanal", Vector3(-8.5, 8.6, -26.5), Vector3(-8.5, 7.4, -400.0))
	await _shot(cam, "04_base_lateral", Vector3(75.0, 22.0, -55.0), Vector3(-8.5, 6.0, -20.0))
	await _shot(cam, "05_claro_desde_fuera", Vector3(-8.5, 11.0, -70.0), Vector3(-8.5, 7.0, -29.0))
	await _shot(cam, "06_hitos_valle", Vector3(-8.5, 12.0, -100.0), Vector3(-8.5, 6.0, -500.0))
	quit()

func _shot(cam: Camera3D, name: String, from: Vector3, to: Vector3) -> void:
	cam.global_position = from
	cam.look_at(to)
	for i in 2:
		await process_frame
	var err := root.get_viewport().get_texture().get_image().save_png(OUT_DIR + name + ".png")
	print("SHOT ", name, " err=", err)
