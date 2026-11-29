class_name SnowcatAudio
extends Node3D
## Audio 3D del snowcat sintetizado en tiempo real: motor diésel, orugas y eventos.
## Sin archivos de audio externos; el driver dummy de --headless también funciona.

const MIX_RATE := 22050.0
const BUFFER_SECONDS := 0.25
const MAX_FRAMES_PER_TICK := 2048
const MAX_SPEED := 14.0
const EVENT_ATTACK := 0.05
const EVENT_LENGTH := {
	"start": 0.6, "stop": 0.5, "door": 0.35,
	"plow": 0.45, "brake": 0.4, "impact": 0.3,
}

## Nivel general del snowcat y atenuación 3D (reflejados en el AudioStreamPlayer3D).
@export var volume_db: float = -6.0
@export var max_distance: float = 90.0
@export var unit_size: float = 5.0
@export var max_db: float = 0.0

var _bus_name: String = "Snowcat"
var _player: AudioStreamPlayer3D
var _playback: AudioStreamGeneratorPlayback
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Objetivo (update_state) y estado suavizado (síntesis), para evitar saltos bruscos.
var _engine_on: bool = false
var _throttle: float = 0.0
var _reverse: bool = false
var _speed_mps: float = 0.0
var _grounded: bool = false
var _braking: bool = false
var _impact: float = 0.0
var _engine_gain: float = 0.0
var _track_gain: float = 0.0
var _smoothed_throttle: float = 0.0
var _rpm: float = 0.2

var _sample_time: float = 0.0
var _engine_phase: float = 0.0
var _growl_phase: float = 0.0
var _lp1: float = 0.0
var _lp2: float = 0.0
var _noise_lp: float = 0.0

var _last_event: String = ""
var _event_kind: String = ""
var _event_gain: float = 0.0
var _event_time: float = 0.0
var _event_queue: Array[Dictionary] = []
var _played_events: Array[String] = []
var _event_logged: bool = false


func _ready() -> void:
	_rng.seed = 770311
	var bus := AudioServer.get_bus_index(_bus_name)
	if bus == -1:
		AudioServer.add_bus()
		bus = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(bus, _bus_name)
		AudioServer.set_bus_volume_db(bus, -18.0)
		AudioServer.add_bus_effect(bus, AudioEffectLimiter.new())
	_player = AudioStreamPlayer3D.new()
	_player.name = "SnowcatStream"
	_player.bus = _bus_name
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
func update_state(engine_on: bool, signed_throttle: float, speed_mps: float,
		grounded: bool, braking: bool, impact: float) -> void:
	_engine_on = engine_on
	_throttle = clampf(absf(signed_throttle), 0.0, 1.0)
	_reverse = signed_throttle < 0.0
	_speed_mps = maxf(speed_mps, 0.0)
	_grounded = grounded
	_braking = braking
	_impact = clampf(impact, 0.0, 1.0)


func trigger_event(kind: String, strength: float) -> void:
	_last_event = kind
	if _event_kind != "" and _event_gain > 0.0:
		_event_queue.append({"kind": kind, "gain": clampf(strength, 0.0, 1.0)})
	else:
		_start_event(kind, strength)


## Un evento nuevo no corta al anterior: se encola para que la puerta también suene.
func _start_event(kind: String, strength: float) -> void:
	_event_kind = kind
	_event_gain = clampf(strength, 0.0, 1.0)
	_event_time = 0.0
	_event_logged = false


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
		var speed_norm := clampf(_speed_mps / MAX_SPEED, 0.0, 1.0)
		var moving: bool = _grounded and _speed_mps > 0.05 and not _braking
		_track_gain = lerpf(_track_gain, speed_norm if moving else 0.0, smoothing)
		# Inercia del motor: la velocidad y el acelerador tardan ~0,4 s en subir el régimen.
		var rpm_target := clampf(0.15 + speed_norm * 0.55 + _smoothed_throttle * 0.4, 0.0, 1.0)
		_rpm += (rpm_target - _rpm) * minf(dt / 0.4, 1.0)

		# Rumble 28-70 Hz con chug de explosiones; reversa invierte la fase del cigüeñal.
		var rumble_freq := lerpf(28.0, 70.0, _rpm)
		_engine_phase = fmod(_engine_phase + TAU * rumble_freq * dt, TAU)
		var phase := _engine_phase + (PI if _reverse else 0.0)
		var rumble := sin(phase) * 0.55 + sin(phase * 2.0) * 0.22
		rumble += sin(phase * 3.0) * (0.16 if _reverse else 0.10)
		var chug := 1.0 + 0.18 * sin(TAU * lerpf(7.0, 11.0, _rpm) * _sample_time)

		# Gruñido 70-180 Hz: ruido filtrado y ticks, desfasados en reversa.
		var growl_freq := lerpf(70.0, 180.0, _rpm)
		_growl_phase = fmod(_growl_phase + TAU * growl_freq * dt, TAU)
		var noise := _rng.randf_range(-1.0, 1.0)
		var noise_cutoff := lerpf(300.0, 900.0, _rpm)
		var noise_alpha := clampf(TAU * noise_cutoff * dt / (1.0 + TAU * noise_cutoff * dt), 0.01, 0.5)
		_noise_lp += noise_alpha * (noise - _noise_lp)
		var ticks := 0.12 * sin(_growl_phase * 7.0) if _growl_phase < 0.35 else 0.0
		var growl := sin(_growl_phase + (PI * 0.5 if _reverse else 0.0)) * (_noise_lp * 0.45 + 0.08) + ticks
		var engine := (rumble * chug + growl * 0.6) * _engine_gain

		# Orugas: ruido paso-bajo 300-3000 Hz con grano 4-16 Hz sobre nieve.
		var cutoff := lerpf(300.0, 3000.0, speed_norm)
		var alpha := clampf(TAU * cutoff * dt / (1.0 + TAU * cutoff * dt), 0.01, 0.7)
		_lp1 += alpha * (noise - _lp1)
		_lp2 += alpha * (_lp1 - _lp2)
		var grain := 0.55 + 0.45 * sin(TAU * lerpf(4.0, 16.0, speed_norm) * _sample_time)
		var tracks := _lp2 * grain * _track_gain * 1.6

		var body := engine * 0.45 + tracks + sin(TAU * 42.0 * _sample_time) * _impact * 0.22
		var sample := clampf(body + _event_sample(dt), -0.6, 0.6)
		_playback.push_frame(Vector2(sample, sample))
		_impact = maxf(0.0, _impact - dt * 2.0)


## Envolvente de 0,05 s de ataque y forma de onda propia para cada evento discreto.
func _event_sample(dt: float) -> float:
	if _event_kind == "" or _event_gain <= 0.0:
		return 0.0
	_event_time += dt
	var length := float(EVENT_LENGTH.get(_event_kind, 0.4))
	if _event_time >= length:
		if _event_queue.is_empty():
			_event_kind = ""
			_event_gain = 0.0
		else:
			var next: Dictionary = _event_queue.pop_front()
			_start_event(str(next.get("kind", "")), float(next.get("gain", 0.0)))
		return 0.0
	if not _event_logged:
		_played_events.append(_event_kind)
		_event_logged = true
	var attack := clampf(_event_time / EVENT_ATTACK, 0.0, 1.0)
	var decay := 1.0 - _event_time / length
	var env := _event_gain * attack * decay * decay
	var t := _event_time
	var value := 0.0
	match _event_kind:
		"start":
			value = sin(TAU * lerpf(55.0, 110.0, t / 0.6) * t) * 0.35
			value += _rng.randf_range(-1.0, 1.0) * 0.25 * (1.0 - t / 0.6)
		"stop":
			value = sin(TAU * lerpf(95.0, 32.0, t / 0.5) * t) * 0.3
		"door":
			value = sin(TAU * 140.0 * t + sin(t * 30.0)) * 0.25
			value += _rng.randf_range(-1.0, 1.0) * 0.12
		"plow":
			value = sin(TAU * lerpf(220.0, 480.0, t / 0.45) * t) * 0.28
		"brake":
			value = _rng.randf_range(-1.0, 1.0) * 0.35
		"impact":
			value = sin(TAU * 60.0 * t) * 0.4
			value += _rng.randf_range(-1.0, 1.0) * 0.3 * (1.0 - t / 0.3)
	return clampf(value * env, -0.6, 0.6)
