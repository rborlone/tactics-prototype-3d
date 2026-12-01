extends Node
## Música, ambiente y efectos de sonido del juego.
##
## main.gd lo crea como hijo y llama a play(), play_at(), music() y ambient(). Los efectos se
## cargan una vez en bancos con variantes (shot_rifle_0, shot_rifle_1...) y cada reproducción
## elige una al azar y varía un poco el tono, para que no suene repetido.
## Los archivos salen de tools/prepare_audio.py; créditos en assets/audio/CREDITOS.md.

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"
const AMBIENT_DIR := "res://assets/audio/ambient/"

## Bancos de efectos: nombre -> número de variantes.
const BANKS := {
	"shot_rifle": 3, "shot_sniper": 3, "shot_pistol": 3, "shot_shotgun": 1,
	"step_soft": 5, "step_hard": 5, "slide": 1, "hit_body": 4, "ricochet": 4, "body_fall": 3,
	"death_scream": 6, "death_groan": 3, "pain": 8, "wilhelm": 1, "explosion": 2, "throw": 1, "heal": 1, "overwatch": 1,
	"turn_start": 1, "ui_click": 2, "ui_select": 1, "ui_open": 1,
}
## Sonido del disparo por arma: [banco, tono].
const WEAPON_SHOT := {
	"Lancer": ["shot_rifle", 1.0], "Hammerburst": ["shot_rifle", 1.12], "Longshot": ["shot_sniper", 1.0],
	"Escopeta": ["shot_shotgun", 1.0], "Pistola": ["shot_pistol", 1.0],
}
## Ambiente por escenario.
const SCENARIO_AMBIENT := {"Desierto": "wind", "Cantera": "wind", "Noche": "night", "Instalación": "industrial"}
## El grito Wilhelm: probabilidad por muerte y separación mínima entre dos (segundos).
const WILHELM_CHANCE := 0.12
const WILHELM_COOLDOWN := 90.0

var music_volume := 0.6
var sfx_volume := 0.8

var _banks := {}
var _music: AudioStreamPlayer
var _music_name := ""
var _ambient: AudioStreamPlayer
var _ambient_name := ""
var _last_wilhelm := -1000.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # la música sigue en el menú de pausa
	for bus in ["Musica", "Efectos"]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	for name: String in BANKS:
		var list: Array[AudioStream] = []
		for i in BANKS[name]:
			var path := SFX_DIR + "%s_%d.wav" % [name, i]
			if ResourceLoader.exists(path):
				list.append(load(path))
		_banks[name] = list
	_music = _make_player("Musica")
	_ambient = _make_player("Musica")
	apply_volumes()


func _make_player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p


func apply_volumes() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Musica"), linear_to_db(maxf(music_volume, 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Efectos"), linear_to_db(maxf(sfx_volume, 0.0001)))


func _pick(bank: String) -> AudioStream:
	var list: Array = _banks.get(bank, [])
	return null if list.is_empty() else list[randi() % list.size()]


## Efecto sin posición (interfaz, avisos).
func play(bank: String, volume_db: float = 0.0, pitch: float = 1.0, pitch_var: float = 0.04) -> void:
	var s := _pick(bank)
	if s == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = "Efectos"
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(1.0 - pitch_var, 1.0 + pitch_var)
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## Efecto en un punto del mundo: se oye más fuerte y del lado de donde ocurre.
func play_at(bank: String, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0, pitch_var: float = 0.06) -> void:
	var s := _pick(bank)
	if s == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.bus = "Efectos"
	p.volume_db = volume_db
	p.unit_size = 14.0  # la cámara está lejos del tablero: atenuación suave
	p.max_db = 3.0
	p.pitch_scale = pitch * randf_range(1.0 - pitch_var, 1.0 + pitch_var)
	p.position = pos
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func shot(weapon: String, pos: Vector3) -> void:
	var w: Array = WEAPON_SHOT.get(weapon, WEAPON_SHOT["Lancer"])
	play_at(w[0], pos, 0.0, w[1])


## Grito al morir: siempre se queja; casi siempre un grito, a veces un estertor y, de vez en
## cuando, el Wilhelm. `voice` es el tono propio del soldado (ver main.gd: _voice_pitch).
func death_cry(pos: Vector3, voice: float = 1.0) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_wilhelm > WILHELM_COOLDOWN and randf() < WILHELM_CHANCE:
		_last_wilhelm = now
		play_at("wilhelm", pos, 2.0, 1.0, 0.0)
	elif randf() < 0.7:
		play_at("death_scream", pos, -2.0, voice, 0.04)
	else:
		play_at("death_groan", pos, 0.0, voice, 0.04)


## Quejido al recibir daño.
func pain(pos: Vector3, voice: float = 1.0) -> void:
	play_at("pain", pos, 0.0, voice, 0.04)


## Cambia la música con un fundido. "" la apaga.
func music(name: String, fade: float = 1.5) -> void:
	_crossfade(_music, name, MUSIC_DIR + name + ".mp3", fade, -4.0, true)


## Ambiente del escenario (viento, noche, industrial). "" lo apaga.
func ambient(scenario: String, fade: float = 2.0) -> void:
	var name: String = SCENARIO_AMBIENT.get(scenario, "")
	_crossfade(_ambient, name, AMBIENT_DIR + name + ".wav", fade, -10.0, false)


func _crossfade(p: AudioStreamPlayer, name: String, path: String, fade: float, vol_db: float, is_music: bool) -> void:
	if (is_music and name == _music_name) or (not is_music and name == _ambient_name):
		return
	if is_music:
		_music_name = name
	else:
		_ambient_name = name
	var tw := create_tween()
	if p.playing:
		tw.tween_property(p, "volume_db", -60.0, fade * 0.5)
	tw.tween_callback(func() -> void:
		p.stop()
		if name == "" or not ResourceLoader.exists(path):
			return
		var s: AudioStream = load(path)
		if s is AudioStreamMP3:
			(s as AudioStreamMP3).loop = true
		elif s is AudioStreamWAV:
			var w := s as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(w.get_length() * w.mix_rate)
		p.stream = s
		p.volume_db = -60.0
		p.play())
	tw.tween_property(p, "volume_db", vol_db, fade)
