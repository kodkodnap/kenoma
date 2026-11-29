class_name SnowcatAudio
extends Node3D
## Audio 3D del snowcat sintetizado en tiempo real: motor diésel y orugas sobre nieve.
## Sin archivos de audio externos; el driver dummy de --headless también funciona.

const MIX_RATE := 22050.0
const BUFFER_SECONDS := 0.25
const MAX_FRAMES_PER_TICK := 2048

## Nivel general del snowcat y atenuación 3D (reflejados en el AudioStreamPlayer3D).
@export var volume_db: float = -12.0
@export var max_distance: float = 90.0
@export var unit_size: float = 7.0
@export var max_db: float = 3.0

var _player: AudioStreamPlayer3D
var _playback: AudioStreamGeneratorPlayback
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Objetivo (update_state) y estado suavizado (síntesis), para evitar saltos bruscos.
var _engine_on: bool = false
var _throttle: float = 0.0
var _speed_mps: float = 0.0
var _grounded: bool = false
var _engine_gain: float = 0.0
var _track_gain: float = 0.0
var _smoothed_throttle: float = 0.0

var _sample_time: float = 0.0
var _engine_phase: float = 0.0
var _lp1: float = 0.0
var _lp2: float = 0.0


func _ready() -> void:
	_rng.seed = 770311
	_player = AudioStreamPlayer3D.new()
	_player.name = "SnowcatStream"
	_player.volume_db = volume_db
	_player.max_distance = max_distance
	_player.unit_size = unit_size
	_player.max_db = max_db
	add_child(_player)

	var generator := AudioStreamGenerator.new()
	generator.mix_rate = MIX_RATE
	generator.buffer_length = BUFFER_SECONDS
	_player.stream = generator
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


## Estado del vehículo. Los valores se validan aquí, en la frontera de la API.
func update_state(engine_on: bool, throttle: float, speed_mps: float, grounded: bool) -> void:
	_engine_on = engine_on
	_throttle = clampf(throttle, 0.0, 1.0)
	_speed_mps = maxf(speed_mps, 0.0)
	_grounded = grounded


func _process(_delta: float) -> void:
	if _player == null:
		return
	if _playback == null:
		_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _playback == null:
		return
	var frames := mini(_playback.get_frames_available(), MAX_FRAMES_PER_TICK)
	if frames <= 0:
		return

	var dt := 1.0 / MIX_RATE
	var smoothing := clampf(dt * 9.0, 0.0, 1.0)
	for _i in frames:
		_sample_time += dt
		_smoothed_throttle = lerpf(_smoothed_throttle, _throttle, smoothing)
		_engine_gain = lerpf(_engine_gain, 1.0 if _engine_on else 0.0, smoothing)
		var moving: bool = _grounded and _speed_mps > 0.05
		var speed_norm := clampf(_speed_mps / 12.0, 0.0, 1.0)
		_track_gain = lerpf(_track_gain, speed_norm if moving else 0.0, smoothing)

		# Diésel: ralentí grave con armónicos y vibración de explosiones (chug).
		var freq := lerpf(31.0, 62.0, _smoothed_throttle)
		_engine_phase = fmod(_engine_phase + TAU * freq * dt, TAU)
		var chug := 1.0 + 0.16 * sin(TAU * lerpf(7.0, 11.0, _smoothed_throttle) * _sample_time)
		var engine := (sin(_engine_phase) * 0.52
			+ sin(_engine_phase * 2.0) * 0.24
			+ sin(_engine_phase * 3.0) * 0.11
			+ sin(_engine_phase * 4.0) * 0.05) * chug * _engine_gain

		# Orugas: ruido paso-bajo con grano rítmico según la velocidad sobre nieve.
		var cutoff := lerpf(420.0, 2400.0, speed_norm)
		var alpha := clampf(TAU * cutoff * dt / (1.0 + TAU * cutoff * dt), 0.01, 0.55)
		var noise := _rng.randf_range(-1.0, 1.0)
		_lp1 += alpha * (noise - _lp1)
		_lp2 += alpha * (_lp1 - _lp2)
		var grain := 0.55 + 0.45 * sin(TAU * (5.0 + speed_norm * 9.0) * _sample_time)
		var tracks := _lp2 * grain * _track_gain * 1.7

		var sample := clampf(engine * 0.55 + tracks, -0.9, 0.9)
		_playback.push_frame(Vector2(sample, sample))
