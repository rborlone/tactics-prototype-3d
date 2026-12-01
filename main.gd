extends Node3D
## Prototipo táctico por turnos en 3D (inspirado en XCOM / Gears Tactics).
## Antes de cada misión eliges tu escuadra (3 soldados, clases repetibles).
## Clic izq.: seleccionar / mover / disparar | 1: habilidad de clase | 2: Vigilancia
## ESPACIO: fin de turno | ESC / clic der.: cancelar | R: volver al menú
## Cámara: Q/E rotar | rueda del ratón zoom | flechas mover

var W := 14  # ancho del tablero (lo fija cada misión)
var H := 9   # alto del tablero
const MAX_AP := 2
const SQUAD_SIZE := 3
const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
const COVER_PENALTY: Array[int] = [0, 25, 45]  # ninguna, media, total
const COVER_NAMES: Array[String] = ["EXPUESTO", "COBERTURA MEDIA", "COBERTURA TOTAL"]
const COVER_COLORS: Array[Color] = [Color(1.0, 0.15, 0.15), Color(1.0, 0.65, 0.15), Color(0.35, 0.7, 1.0)]
const CLASS_ORDER: Array[String] = ["Soldado", "Francotirador", "Pesado", "Explorador", "Apoyo"]

# Estadísticas por clase
const CLS := {
	"Soldado": {"base": "Diaz", "hp": 6, "aim": 70, "dmg": 3, "rng": 8, "move": 5, "skill": "granada", "color": Color(0.25, 0.6, 1.0)},
	"Francotirador": {"base": "Kait", "hp": 4, "aim": 80, "dmg": 4, "rng": 12, "move": 5, "skill": "certero", "color": Color(0.3, 0.85, 0.45)},
	"Pesado": {"base": "Cole", "hp": 8, "aim": 60, "dmg": 3, "rng": 7, "move": 4, "skill": "rafaga", "color": Color(0.95, 0.55, 0.2)},
	"Explorador": {"base": "Sam", "hp": 5, "aim": 65, "dmg": 2, "rng": 8, "move": 6, "skill": "carrera", "color": Color(0.3, 0.9, 0.9)},
	"Apoyo": {"base": "Mira", "hp": 5, "aim": 65, "dmg": 2, "rng": 8, "move": 5, "skill": "botiquin", "color": Color(0.85, 0.45, 0.95)},
}

# Armas: modifican las estadísticas base de la clase
const WEAPON_ORDER: Array[String] = ["Lancer", "Escopeta", "Longshot", "Hammerburst", "Pistola"]
const WEAPONS := {
	"Lancer": {"aim": 0, "dmg": 0, "rng": 0, "move": 0, "gun": 0.5,
		"desc": "Fusil de asalto equilibrado, sin modificadores."},
	"Escopeta": {"aim": 10, "dmg": 2, "rng": -4, "move": 0, "gun": 0.35,
		"desc": "Escopeta: +2 daño y +10 puntería, pero alcance -4."},
	"Longshot": {"aim": 10, "dmg": 1, "rng": 4, "move": -1, "gun": 0.9,
		"desc": "Rifle de francotirador: +4 alcance, +1 daño, +10 puntería, pero -1 movimiento."},
	"Hammerburst": {"aim": 10, "dmg": -1, "rng": 2, "move": 0, "gun": 0.6,
		"desc": "Fusil de precisión: +10 puntería y +2 alcance, pero -1 daño."},
	"Pistola": {"aim": 15, "dmg": 1, "rng": -3, "move": 1, "gun": 0.3,
		"desc": "Pistola pesada: +15 puntería, +1 daño y +1 movimiento, pero alcance -3."},
}

# Densidad de obstáculos: [llenos, medios] (el índice 0 usa el mapa clásico fijo)
const DENSITY_NAMES: Array[String] = ["Clásico (fijo)", "Pocos", "Normal", "Muchos"]
const DENSITY_COUNTS: Array = [[0, 0], [4, 5], [6, 8], [9, 12]]
# Dificultad: "ai" es el nivel de inteligencia (0 básica, 1 táctica, 2 experta).
#   0: dispara sin estrategia, usa habilidades rara vez y no busca cobertura.
#   1: elige mejores objetivos, usa cobertura y habilidades de clase con criterio.
#   2: además flanquea, evita zonas peligrosas, concentra fuego y usa vigilancia.
const DIFFICULTY: Array[Dictionary] = [
	{"name": "Fácil", "ai": 0, "count": 3, "hp": -1,
		"desc": "3 enemigos con -1 HP. Disparan sin estrategia y rara vez usan sus habilidades."},
	{"name": "Normal", "ai": 1, "count": 4, "hp": 0,
		"desc": "4 enemigos. Usan cobertura, eligen mejores objetivos y emplean sus habilidades de clase."},
	{"name": "Difícil", "ai": 2, "count": 4, "hp": 1,
		"desc": "4 enemigos con +1 HP. Flanquean, evitan zonas peligrosas, concentran fuego y usan vigilancia."},
]

# Escuadra enemiga aleatoria: máximo de unidades por clase (para que no salga injusta)
const ENEMY_CAPS := {"Soldado": 2, "Francotirador": 1, "Pesado": 2, "Explorador": 2, "Apoyo": 1}
# Valor de cada clase como objetivo prioritario para la IA experta
const CLASS_VALUE := {"Soldado": 1.0, "Francotirador": 1.5, "Pesado": 0.8, "Explorador": 1.0, "Apoyo": 1.5}
# Distancia ideal de combate de cada clase para la IA (el francotirador usa alcance - 2)
const IDEAL_DIST := {"Soldado": 5, "Pesado": 4, "Explorador": 3, "Apoyo": 6}

const COVER_MARGIN := 4  # los obstáculos no aparecen a menos de esta distancia de las zonas de despliegue

# Habilidades de clase (la Vigilancia es común a todas)
const SKILLS := {
	"granada": {"name": "Granada", "ap": 1, "cd": 3,
		"desc": "Explosión 3x3 (daño 3, afecta a aliados). Alcance 6, necesita línea de visión. Enfriamiento 3.",
		"hint": "Elige una casilla para lanzar la granada (ESC cancela)."},
	"certero": {"name": "Tiro certero", "ap": 2, "cd": 2,
		"desc": "+40 de puntería y +2 de daño. Cuesta 2 AP. Enfriamiento 2.",
		"hint": "Elige un enemigo para el tiro certero."},
	"rafaga": {"name": "Ráfaga", "ap": 2, "cd": 2,
		"desc": "3 disparos seguidos con -20 de puntería. Cuesta 2 AP. Enfriamiento 2.",
		"hint": "Elige un enemigo para la ráfaga."},
	"carrera": {"name": "Carrera", "ap": 1, "cd": 2,
		"desc": "Se mueve hasta 10 casillas por 1 AP. Enfriamiento 2.",
		"hint": "Elige a dónde correr."},
	"botiquin": {"name": "Botiquín", "ap": 1, "cd": 2,
		"desc": "Cura 3 HP a un aliado herido a 4 casillas o menos (o a sí mismo). Enfriamiento 2.",
		"hint": "Elige un aliado herido."},
}
# Modelos 3D (generados con tools/make_assets.py). Si falta alguno, se usan formas simples.
const MODEL_DIR := "res://assets/models/"
# Assets realistas de Poly Haven (CC0), bajados con tools/fetch_polyhaven.py
const REAL_DIR := "res://assets/realistic/"
const HDRI_PATH := "res://assets/realistic/hdri/industrial_sunset_02_puresky_1k.hdr"
const HELP_TEXT := """[b]Objetivo[/b]
Elimina a todos los enemigos antes de que eliminen a tu escuadra.

[b]Turnos y puntos de acción (AP)[/b]
Cada soldado tiene 2 AP por turno. Mover, disparar, usar la habilidad de clase o ponerse en vigilancia cuestan AP; la rueda de acciones muestra el costo de cada cosa. Una baja devuelve 1 AP a quien la causa.

[b]Cobertura y flanqueo[/b]
El láser y la etiqueta de cada enemigo indican su cobertura: [color=#ff6666]rojo = expuesto[/color], [color=#ffaa33]naranja = cobertura media (-25% de acierto)[/color], [color=#66b8ff]azul = cobertura total (-45%)[/color]. Atacar desde un lado sin cobertura (flanquear) la ignora. Las coberturas altas también bloquean la línea de visión.

[b]Vigilancia[/b]
El soldado dispara (-10 de puntería) al primer rival que se mueva a su vista durante el turno contrario. Vale para los dos bandos.

[b]Controles[/b]
Clic: seleccionar, mover o disparar
Clic derecho o Tab: rueda de acciones
1: habilidad de clase    2: vigilancia    Espacio: fin de turno
ESC: cancelar o abrir este menú    R: reiniciar misión
Botón central del mouse + arrastrar: rotar e inclinar la cámara    Q / E: rotar
Arrastrar con clic izquierdo, flechas, WASD o el mouse en el borde: mover la cámara
Rueda del mouse: zoom    F: centrar en el soldado seleccionado
F11: pantalla completa"""
# Misiones: carpetas donde se buscan los .json (las del juego y las del jugador)
const MISSION_DIRS: Array[String] = ["res://missions", "user://missions"]
const CAMPAIGN_DIRS: Array[String] = ["res://campaigns", "user://campaigns"]
const MIN_BOARD := 8
const MAX_BOARD := 80
const MAX_UNITS := 14

# Escenarios: terreno, luz, cielo y niebla de cada ambientación
const SCENARIOS := {
	"Desierto": {"ground": "aerial_sand", "tile": 3.0, "slab": "concrete_floor_01", "sky": true, "bg": Color(0.05, 0.06, 0.08),
		"sun_color": Color(1.0, 0.68, 0.42), "sun_energy": 1.35, "sun_rot": Vector3(-26, -52, 0),
		"fill_color": Color(0.55, 0.65, 0.90), "fill_energy": 0.18, "ambient": Color(0.58, 0.42, 0.32), "ambient_energy": 0.85,
		"fog": Color(0.62, 0.40, 0.26), "fog_density": 0.010, "exposure": 1.0, "saturation": 1.10, "rocas": 1.0, "chatarra": 1},
	"Cantera": {"ground": "rock_ground_02", "tile": 2.5, "slab": "concrete_floor_01", "sky": true, "bg": Color(0.05, 0.06, 0.08),
		"sun_color": Color(1.0, 0.93, 0.82), "sun_energy": 1.55, "sun_rot": Vector3(-44, -38, 0),
		"fill_color": Color(0.60, 0.68, 0.85), "fill_energy": 0.22, "ambient": Color(0.52, 0.50, 0.50), "ambient_energy": 0.85,
		"fog": Color(0.55, 0.57, 0.62), "fog_density": 0.007, "exposure": 0.95, "saturation": 0.95, "rocas": 1.8, "chatarra": 1},
	"Instalación": {"ground": "concrete_floor_01", "tile": 2.0, "slab": "rust_coarse_01", "sky": true, "bg": Color(0.05, 0.06, 0.08),
		"sun_color": Color(0.82, 0.90, 1.0), "sun_energy": 1.05, "sun_rot": Vector3(-50, 25, 0),
		"fill_color": Color(1.0, 0.75, 0.55), "fill_energy": 0.22, "ambient": Color(0.34, 0.40, 0.50), "ambient_energy": 0.95,
		"fog": Color(0.13, 0.17, 0.23), "fog_density": 0.015, "exposure": 1.0, "saturation": 0.95, "rocas": 0.6, "chatarra": 3},
	"Noche": {"ground": "aerial_sand", "tile": 3.0, "slab": "concrete_floor_01", "sky": false, "bg": Color(0.015, 0.025, 0.06),
		"sun_color": Color(0.55, 0.68, 1.0), "sun_energy": 0.70, "sun_rot": Vector3(-38, -20, 0),
		"fill_color": Color(0.35, 0.45, 0.80), "fill_energy": 0.12, "ambient": Color(0.12, 0.16, 0.30), "ambient_energy": 1.10,
		"fog": Color(0.03, 0.05, 0.11), "fog_density": 0.020, "exposure": 1.2, "saturation": 1.0, "rocas": 1.0, "chatarra": 1},
}
const FLOOR_VARIANTS := 4  # texturas del suelo: assets/textures/floor_0.png ... floor_3.png
const LOOPING_ANIMS: Array[String] = ["idle", "run", "crouch", "watch", "idle_hurt"]
## Animaciones que no se interrumpen al refrescar la postura (al terminar, vuelve a la postura de reposo).
const ACTION_ANIMS: Array[String] = ["run", "slide", "hit", "crouch_hit", "shoot", "cover_shoot", "throw"]
const CAM_SMOOTH := 12.0          # rapidez con que la cámara alcanza su destino
const CAM_PITCH_MIN := 28.0
const CAM_PITCH_MAX := 78.0
const EDGE_SCROLL_PX := 14.0     # margen del borde de la pantalla que desplaza la cámara
## Cursores: forma de Godot -> [imagen, punto activo].
const CURSORS := {
	Input.CURSOR_ARROW: ["flecha", Vector2(3, 3)], Input.CURSOR_MOVE: ["mover", Vector2(24, 34)],
	Input.CURSOR_CROSS: ["atacar", Vector2(24, 24)], Input.CURSOR_HELP: ["habilidad", Vector2(24, 24)],
	Input.CURSOR_FORBIDDEN: ["bloqueado", Vector2(24, 24)], Input.CURSOR_DRAG: ["arrastrar", Vector2(24, 24)],
}
const SLIDE_TIME := 0.45  # duración del último tramo cuando el soldado se barre hacia una cobertura
const RUN_STEP_TIME := 0.2  # segundos por casilla corriendo (acompasado con el ciclo de "run": 0,53 s, ~2,7 m)
const TURN_TIME := 0.12     # giro hacia la siguiente casilla
# Polvo que levantan los pies según el suelo del escenario (sin entrada = suelo duro, no levanta).
const GROUND_DUST := {"Desierto": Color(0.70, 0.55, 0.40, 0.42), "Noche": Color(0.30, 0.31, 0.38, 0.38),
	"Cantera": Color(0.60, 0.57, 0.52, 0.36)}
## Efectos del disparo por arma: largo y grosor del trazador (m), velocidad (m/s), perdigones y color.
const WEAPON_FX := {
	"Lancer": {"len": 0.45, "r": 0.016, "speed": 85.0, "pellets": 1, "color": Color(1.0, 0.82, 0.35)},
	"Escopeta": {"len": 0.22, "r": 0.011, "speed": 70.0, "pellets": 6, "color": Color(1.0, 0.7, 0.3)},
	"Longshot": {"len": 0.70, "r": 0.020, "speed": 150.0, "pellets": 1, "color": Color(1.0, 0.95, 0.7)},
	"Hammerburst": {"len": 0.42, "r": 0.015, "speed": 95.0, "pellets": 1, "color": Color(1.0, 0.78, 0.3)},
	"Pistola": {"len": 0.30, "r": 0.013, "speed": 70.0, "pellets": 1, "color": Color(1.0, 0.8, 0.4)},
}
const COVER_PEEK_DELAY := 0.27  # segundos hasta el disparo en "cover_shoot" (el fogonazo coincide con el retroceso)
const THROW_RELEASE_DELAY := 0.33  # segundos hasta que la granada sale de la mano en "throw"
const CLASS_SCALE := {
	"Pesado": Vector3(1.12, 1.0, 1.12),
	"Francotirador": Vector3(0.95, 1.05, 0.95),
	"Explorador": Vector3(0.95, 0.98, 0.95),
}
const GRENADE_RANGE := 6
const DASH_RANGE := 10
const HEAL_RANGE := 4

class Unit:
	var uname: String
	var cls: String
	var team: int  # 0 = jugador, 1 = enemigo
	var pos: Vector2i
	var hp: int
	var max_hp: int
	var ap: int = 2
	var aim: int
	var dmg: int
	var rng: int
	var move_range: int = 5
	var skill: String = ""
	var weapon: String = ""
	var cd: int = 0
	var watch: bool = false
	var node: Node3D
	var label: Label3D
	var model: Node3D  # modelo 3D importado (null si se usan las formas de respaldo)
	var anim: AnimationPlayer
	var muzzle_node: Node3D
	var arm_ik: SkeletonModifier3D  # brazos al arma (arm_ik.gd); se apaga al lanzar o morir

	func _init(n: String, c: String, t: int, p: Vector2i, h: int, a: int, d: int, r: int) -> void:
		uname = n
		cls = c
		team = t
		pos = p
		hp = h
		max_hp = h
		aim = a
		dmg = d
		rng = r

var cover := {}  # Vector2i -> 1 (media) | 2 (total)
var units: Array[Unit] = []
var selected: Unit = null
var hover := Vector2i(-1, -1)
var player_turn := true
var busy := false
var game_over := false
var in_menu := true
var skill_mode := false
var message := ""
var squad_choice: Array[int] = [0, 1, 2]
var weapon_choice: Array[int] = [0, 0, 0]
var density_choice := 2
var difficulty_choice := 1
var world_env: WorldEnvironment
var ai_level := 1
## Gancho para futuras plantillas de etapas. Si trae "enemies" (lista de {"cls", "weapon"})
## se usa esa escuadra en lugar de la aleatoria; "intro" es el texto de contexto inicial.
## Ej.: {"name": "Emboscada", "intro": "...", "enemies": [{"cls": "Pesado", "weapon": "Escopeta"}]}
var stage: Dictionary = {}
var cover_root: Node3D
var laser: MeshInstance3D
var laser_dot: MeshInstance3D
var laser_label: Label3D

var cam: Camera3D
var pivot: Node3D
var cam_dist := 16.0
var cam_pitch := 49.0  # grados sobre el horizonte
# Destinos de la cámara: el teclado y el mouse los mueven y _process acerca la cámara con suavidad.
var cam_pos_t := Vector3.ZERO
var cam_yaw_t := 0.0
var cam_dist_t := 16.0
var cam_pitch_t := 49.0
var mid_drag := false          # botón central: rotar e inclinar
var left_down := false         # clic izquierdo apretado (puede ser clic o arrastre)
var left_press_pos := Vector2.ZERO
var left_dragging := false     # arrastrando el terreno para mover la cámara
var cursor_shape := -1
var markers: Node3D
var region_root: Node3D
var sel_ring: MeshInstance3D
var region_key := ""
var ring_t := 0.0
var hud_layer: CanvasLayer
var hud_msg: Label
var hud_info: Label
var btn_end: Button
var missions: Array[Dictionary] = []
var current_mission: Dictionary = {}
var squad_mission: Dictionary = {}
var current_scenario := "Desierto"
var mission_diff := 1
var player_spawns: Array[Vector2i] = []
var enemy_spawns: Array[Vector2i] = []
var player_yaw := -90.0
var enemy_yaw := 90.0
var board_root: Node3D
var _blood_material: StandardMaterial3D
var corpse_root: Node3D  # cuerpos y manchas de sangre (se limpian con el tablero)
var sun_light: DirectionalLight3D
var fill_light: DirectionalLight3D
var cam_max := 30.0
var mission_layer: CanvasLayer
var mission_list: ItemList
var mission_title: Label
var mission_meta: Label
var mission_detail: RichTextLabel
var mission_json: TextEdit
var mission_json_btn: Button
var mission_start_btn: Button
var selected_mission := -1   # fila elegida en la lista de la pantalla de misiones
var campaigns: Array[Dictionary] = []
var campaign_idx := 0
var campaign_ctx := ""        # id de la campaña en curso ("" = misión suelta)
var mission_mode := "campana"  # "campana" | "libre"
var campaign_save_path := "user://campaign.cfg"
var list_rows: Array[Dictionary] = []
var title_layer: CanvasLayer        # menú principal
var title_desc: Label
var title_camp_btn: Button
var mission_screen_title: Label
var mission_folder_btn: Button
var camp_select: OptionButton
var camp_label: Label
var camp_reset_btn: Button
var camp_reset_armed := false
var brief_layer: CanvasLayer
var brief_mission: Dictionary = {}
var brief_title: Label
var brief_meta: Label
var brief_story: RichTextLabel
var brief_map: Control
var end_epilogue: RichTextLabel
var btn_next: Button
var next_mission_id := ""
var btn_menu: Button
var pause_layer: CanvasLayer
var pause_open := false
var pause_page := "main"
var pause_pages := {}
var log_view: RichTextLabel
var log_filter := 0
var log_status: Label
var status_view: RichTextLabel
var confirm_label: Label
var confirm_yes := Callable()
var end_layer: CanvasLayer
var end_title: Label
var end_sub: Label
var end_stats: RichTextLabel
var battle_log: Array[Dictionary] = []   # {turn, side (0 tú, 1 enemigo, 2 sistema), text}
var turn_number := 1
var turn_banner: CanvasLayer  # aviso de cambio de turno en el centro de la pantalla
var stats := {}
var mission_info := {}
var last_mission := {}
var settings: Node  # settings.gd: ajustes guardados
var options: CanvasLayer  # options_menu.gd
var audio: Node  # audio.gd: música, ambiente y efectos
var grid_node: MeshInstance3D
## Sobrevive a reload_current_scene(): reiniciar o volver al inicio recarga la escena entera, lo que
## cancela con seguridad cualquier animación o turno enemigo en curso.
static var _persist: Dictionary = {}
var wheel_layer: CanvasLayer
var wheel: Control
var wheel_open := false
var wheel_drag := false       # abierta con el clic derecho aún presionado (modo arrastrar y soltar)
var wheel_center := Vector2.ZERO
var wheel_hover := -1
var action_mode := ""         # "", "move" o "shoot": filtra lo que se resalta y acepta
var menu_layer: CanvasLayer
var menu_descs: Array[Label] = []


func _ready() -> void:
	randomize()
	settings = preload("res://settings.gd").new()
	add_child(settings)
	settings.load_cfg()
	settings.apply_display()
	audio = preload("res://audio.gd").new()
	audio.music_volume = settings.music_volume
	audio.sfx_volume = settings.sfx_volume
	add_child(audio)
	campaign_ctx = _persist.get("campaign", "")
	if _persist.has("squad"):  # tras un reinicio se recuerdan las elecciones del menú
		squad_choice.assign(_persist["squad"])
		weapon_choice.assign(_persist["weapons"])
		density_choice = _persist["density"]
		difficulty_choice = _persist["difficulty"]
		stage = _persist.get("stage", {})
	_build_environment()
	_apply_quality()
	_apply_settings()
	_build_hud()
	_init_menu_layer()
	_build_mission_screen()
	_build_title_screen()
	_build_briefing()
	_load_missions()
	_load_campaigns()
	_build_camera()
	_build_laser()
	_build_wheel()
	_build_pause()
	_build_end_screen()
	options = preload("res://options_menu.gd").new()
	add_child(options)
	options.setup(self)
	for shape in CURSORS:
		var path := "res://assets/ui/cursor_%s.png" % CURSORS[shape][0]
		if ResourceLoader.exists(path):
			Input.set_custom_mouse_cursor(load(path), shape, CURSORS[shape][1])
	var pending: String = _persist.get("pending", "")
	_persist.erase("pending")
	match pending:
		"same":
			current_mission = _persist.get("mission", {})
			_start_mission(true)
		"new":
			current_mission = _persist.get("mission", {})
			_start_mission(false)
		"briefing":
			_show_menu()
			var mi := _find_mission_index(str(_persist.get("brief_mission", "")))
			if mi >= 0:
				_open_briefing(missions[mi])
		_:
			_show_menu()


# ---------- Construcción de la escena ----------

func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	return m


func _glow_mat(color: Color, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.emission_enabled = true
	m.emission = color
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _tile_to_world(p: Vector2i) -> Vector3:
	return Vector3(p.x - W / 2.0 + 0.5, 0.0, p.y - H / 2.0 + 0.5)


func _box(size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(color)
	mi.position = pos
	return mi


func _build_environment() -> void:
	var real := ResourceLoader.exists(HDRI_PATH)
	var env := Environment.new()
	var sky := Sky.new()
	if real:
		# Cielo HDR de atardecer: da la luz ambiental, los reflejos y el fondo.
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(HDRI_PATH)
		sky.sky_material = pano
		env.background_mode = Environment.BG_SKY
	else:
		var sky_mat := ProceduralSkyMaterial.new()
		sky_mat.sky_top_color = Color(0.16, 0.24, 0.42)
		sky_mat.sky_horizon_color = Color(0.50, 0.55, 0.66)
		sky_mat.ground_horizon_color = Color(0.30, 0.32, 0.38)
		sky_mat.ground_bottom_color = Color(0.05, 0.06, 0.08)
		sky.sky_material = sky_mat
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.05, 0.06, 0.08)
	env.sky = sky
	if real:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.58, 0.42, 0.32)  # cálido: evita el tinte rosado del cielo
		env.ambient_light_energy = 0.85
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0 if real else 0.9
	env.ssao_enabled = true
	env.ssao_radius = 1.2 if real else 0.9
	env.ssao_intensity = 2.0 if real else 2.2
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.10 if real else 1.15
	env.adjustment_contrast = 1.08
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.40, 0.26) if real else Color(0.10, 0.12, 0.17)
	env.fog_density = 0.010 if real else 0.012
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	world_env = we
	# Sol bajo y cálido (sombras largas) + luz de relleno fría desde el lado opuesto
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-26, -52, 0) if real else Vector3(-52, -38, 0)
	sun.light_color = Color(1.0, 0.68, 0.42) if real else Color(1.0, 0.93, 0.80)
	sun.light_energy = 1.35 if real else 0.95
	sun.light_angular_distance = 1.2
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	# Una sola cascada de sombras (la cámara ve una zona acotada): mucho más barato
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 34.0
	add_child(sun)
	sun_light = sun
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-35, 140, 0)
	fill.light_color = Color(0.55, 0.65, 0.90) if real else Color(0.45, 0.60, 1.0)
	fill.light_energy = 0.18 if real else 0.40
	add_child(fill)
	fill_light = fill


## Aplica sombras, suavizado, oclusión ambiental y resplandor (ver settings.gd).
func _apply_quality() -> void:
	settings.apply_graphics(world_env.environment if world_env != null else null, sun_light)


func _save_settings() -> void:
	settings.save_cfg()


## Velocidad de animaciones y rejilla (la calidad gráfica se aplica en _apply_quality).
func _apply_settings() -> void:
	Engine.time_scale = settings.ANIM_SPEEDS[settings.anim_speed]
	if grid_node != null:
		grid_node.visible = settings.show_grid


## Materiales del suelo: [variante][0 = casilla clara, 1 = casilla oscura]. Vacío si no hay texturas.
func _floor_materials() -> Array:
	var mats: Array = []
	for i in FLOOR_VARIANTS:
		var path := "res://assets/textures/floor_%d.png" % i
		if not ResourceLoader.exists(path):
			return []
		var tex := load(path) as Texture2D
		var pair: Array = []
		for shade in [1.0, 0.86]:  # alterna claro/oscuro para marcar el tablero
			var m := StandardMaterial3D.new()
			m.albedo_texture = tex
			m.albedo_color = Color(shade, shade, shade)
			m.roughness = 0.85
			m.metallic = 0.15
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			pair.append(m)
		mats.append(pair)
	return mats


func _build_board() -> void:
	# El tablero se construye al empezar cada misión, con el tamaño y el escenario de esa misión.
	if board_root != null:
		board_root.queue_free()
	board_root = Node3D.new()
	add_child(board_root)
	cover_root = Node3D.new()
	board_root.add_child(cover_root)
	markers = Node3D.new()
	board_root.add_child(markers)
	corpse_root = Node3D.new()
	board_root.add_child(corpse_root)
	region_root = Node3D.new()
	board_root.add_child(region_root)
	region_key = ""
	sel_ring = _make_ring(0.50, 0.075, Color(0.25, 1.0, 0.45))  # marca verde de la unidad elegida
	sel_ring.visible = false
	board_root.add_child(sel_ring)
	grid_node = null
	var scn: Dictionary = SCENARIOS.get(current_scenario, SCENARIOS["Desierto"])
	if _realistic_assets_available():
		_build_realistic_ground(scn)
		_scatter_decor(scn)
	else:
		_build_board_tiles()
	_apply_settings()


## Ajusta la iluminación, la niebla y el cielo al escenario de la misión.
func _apply_scenario(scn_name: String) -> void:
	current_scenario = scn_name
	if world_env == null or sun_light == null or not ResourceLoader.exists(HDRI_PATH):
		return
	var s: Dictionary = SCENARIOS[scn_name]
	var env := world_env.environment
	env.ambient_light_color = s["ambient"]
	env.ambient_light_energy = s["ambient_energy"]
	env.fog_light_color = s["fog"]
	env.fog_density = s["fog_density"]
	env.tonemap_exposure = s["exposure"]
	env.adjustment_saturation = s["saturation"]
	if s["sky"]:
		env.background_mode = Environment.BG_SKY
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = s["bg"]
	sun_light.light_color = s["sun_color"]
	sun_light.light_energy = s["sun_energy"]
	sun_light.rotation_degrees = s["sun_rot"]
	fill_light.light_color = s["fill_color"]
	fill_light.light_energy = s["fill_energy"]


func _build_realistic_ground(scn: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(current_mission.get("id", "base")))  # el terreno de cada misión siempre es el mismo
	var ground_tex: String = scn["ground"]
	if not ResourceLoader.exists(REAL_DIR + "textures/%s_diff.jpg" % ground_tex):
		ground_tex = "aerial_sand"
	var sand := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	var span := maxf(W, H) + 140.0
	plane.size = Vector2(span, span)
	sand.mesh = plane
	sand.material_override = _pbr_material(ground_tex, float(scn["tile"]))
	sand.position.y = -0.01
	board_root.add_child(sand)
	# Losas de una instalación abandonada, alineadas a la grilla (más cuanto mayor es el tablero)
	var slab_tex: String = scn["slab"]
	if not ResourceLoader.exists(REAL_DIR + "textures/%s_diff.jpg" % slab_tex):
		slab_tex = "concrete_floor_01"
	for i in clampi(int(W * H / 140.0), 2, 14):
		var w := rng.randi_range(3, mini(8, W))
		var h := rng.randi_range(2, mini(4, H))
		var x0 := rng.randi_range(0, W - w)
		var y0 := rng.randi_range(0, H - h)
		var slab := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, 0.02, h)
		slab.mesh = bm
		var slab_mat := _pbr_material(slab_tex, 2.0)
		slab_mat.albedo_color = Color(0.62, 0.58, 0.55)
		slab.material_override = slab_mat
		slab.position = _tile_to_world(Vector2i(x0, y0)) + Vector3((w - 1) / 2.0, 0.01 + i * 0.0004, (h - 1) / 2.0)
		board_root.add_child(slab)
	# Líneas de la grilla, tenues, para que se lean las casillas sin romper el realismo
	var grid := ImmediateMesh.new()
	grid.surface_begin(Mesh.PRIMITIVE_LINES)
	for x in W + 1:
		grid.surface_add_vertex(Vector3(x - W / 2.0, 0.025, -H / 2.0))
		grid.surface_add_vertex(Vector3(x - W / 2.0, 0.025, H / 2.0))
	for y in H + 1:
		grid.surface_add_vertex(Vector3(-W / 2.0, 0.025, y - H / 2.0))
		grid.surface_add_vertex(Vector3(W / 2.0, 0.025, y - H / 2.0))
	grid.surface_end()
	var gm := MeshInstance3D.new()
	gm.mesh = grid
	var line_mat := _unshaded_mat()
	line_mat.albedo_color = Color(1, 1, 1, 0.07)
	gm.material_override = line_mat
	gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grid_node = gm
	board_root.add_child(gm)


func _limit_visibility(node: Node, dist: float) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).visibility_range_end = dist
	for c in node.get_children():
		_limit_visibility(c, dist)


## Acantilados, rocas e instalaciones abandonadas alrededor del tablero (fuera de la zona de juego).
func _scatter_decor(scn: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(current_mission.get("id", "base"))) + 99
	var decor := Node3D.new()
	board_root.add_child(decor)
	var hw := W / 2.0
	var hh := H / 2.0
	# Acantilados al fondo (norte) y a los lados; el sur, por donde mira la cámara, queda despejado
	var n_back := maxi(2, ceili(W / 14.0))
	for i in n_back:
		var c := _load_prop("namaqualand_cliff_01", -1.0, rng.randf_range(11.0, 14.0))
		if c != null:
			c.position = Vector3(-hw + (i + 0.5) * W / float(n_back), -0.1, -hh - rng.randf_range(4.0, 6.0))
			c.rotation_degrees.y = 180.0 * rng.randi_range(0, 1)
			decor.add_child(c)
	var n_side := maxi(1, ceili(H / 16.0))
	for side in [-1, 1]:
		for i in n_side:
			var c2 := _load_prop("namaqualand_cliff_01", -1.0, rng.randf_range(10.0, 13.0))
			if c2 != null:
				c2.position = Vector3(side * (hw + rng.randf_range(4.0, 6.5)), -0.1, -hh + (i + 0.5) * H / float(n_side))
				c2.rotation_degrees.y = -90.0 * side
				decor.add_child(c2)
	# Rocas repartidas alrededor (nunca dentro del tablero ni de su margen)
	var rocks := ["namaqualand_boulder_02", "boulder_01", "namaqualand_boulders_01", "namaqualand_boulders_01"]
	var want := clampi(int((W + H) * 0.35 * float(scn.get("rocas", 1.0))), 8, 36)
	var tries := 0
	var placed := 0
	while placed < want and tries < want * 25:
		tries += 1
		var pos := Vector3(rng.randf_range(-hw - 11.0, hw + 11.0), 0.0, rng.randf_range(-hh - 11.0, hh + 7.0))
		if absf(pos.x) < hw + 1.8 and pos.z > -hh - 1.8 and pos.z < hh + 1.8:
			continue
		var kind: String = rocks[rng.randi_range(0, rocks.size() - 1)]
		var len := rng.randf_range(1.2, 2.4) if kind != "namaqualand_boulders_01" else rng.randf_range(1.0, 1.6)
		var r := _load_prop(kind, -1.0, len)
		if r == null:
			continue
		r.position = pos
		r.rotation_degrees.y = rng.randf_range(0.0, 360.0)
		decor.add_child(r)
		placed += 1
	# Restos industriales del puesto abandonado (más en los escenarios industriales)
	for k in maxi(1, int(scn.get("chatarra", 1))):
		var sx := 1.0 if rng.randf() < 0.5 else -1.0
		var cx := sx * (hw + rng.randf_range(2.0, 3.2))
		var cz := rng.randf_range(-hh * 0.6, hh * 0.6)
		var junk := [["old_military_compressor", Vector3(cx, 0, cz), 1.5, rng.randf_range(0.0, 90.0)],
			["barrel_03", Vector3(cx + 0.6, 0, cz + 1.8), 0.9, 0.0], ["barrel_03", Vector3(cx + 1.2, 0, cz + 2.5), 0.9, 30.0],
			["barrel_03", Vector3(cx + 0.3, 0, cz + 2.7), 0.9, 80.0], ["metal_jerrycan", Vector3(cx + 0.9, 0, cz + 3.3), 0.45, 20.0],
			["old_military_crate", Vector3(cx - 0.2, 0, cz - 2.2), -1.0, 15.0]]
		for j in junk:
			var prop: Node3D
			if j[2] > 0.0:
				prop = _load_prop(j[0], j[2])
			else:
				prop = _load_prop(j[0], -1.0, 1.4)
			if prop != null:
				prop.position = j[1]
				prop.rotation_degrees.y = j[3]
				decor.add_child(prop)
	_limit_visibility(decor, 120.0)


## Tablero de casillas con texturas generadas por código (respaldo si no hay assets realistas).
func _build_board_tiles() -> void:
	var mats := _floor_materials()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260101  # el suelo siempre se ve igual
	for x in W:
		for y in H:
			var base := _tile_to_world(Vector2i(x, y))
			var dark := (x + y) % 2 == 1
			if mats.is_empty():
				var shade := 0.34 if dark else 0.30
				board_root.add_child(_box(Vector3(0.96, 0.2, 0.96), base + Vector3(0, -0.1, 0), Color(shade, shade + 0.03, shade)))
				continue
			# Variante de textura al azar (la placa lisa es la más común) y giro de 90°.
			var r := rng.randf()
			var variant := 0 if r < 0.55 else (1 if r < 0.65 else (2 if r < 0.85 else 3))
			var tile := _box(Vector3(0.96, 0.2, 0.96), base + Vector3(0, -0.1, 0), Color.WHITE)
			tile.material_override = mats[variant][1 if dark else 0]
			tile.rotation_degrees.y = rng.randi_range(0, 3) * 90.0
			board_root.add_child(tile)
	# Piso oscuro bajo el tablero: evita el vacío negro alrededor y deja ver las juntas.
	board_root.add_child(_box(Vector3(maxf(W, H) + 30.0, 0.1, maxf(W, H) + 30.0), Vector3(0, -0.26, 0), Color(0.045, 0.05, 0.06)))


## Mapa clásico fijo del tablero de 14×9.
func _classic_cover() -> void:
	for p in [Vector2i(4, 2), Vector2i(4, 3), Vector2i(7, 5), Vector2i(7, 6), Vector2i(9, 1), Vector2i(10, 7)]:
		cover[p] = 2
	for p in [Vector2i(3, 6), Vector2i(5, 5), Vector2i(6, 2), Vector2i(8, 3), Vector2i(8, 4), Vector2i(10, 4), Vector2i(11, 2)]:
		cover[p] = 1


## Puntos de despliegue: el jugador en un extremo del tablero y el enemigo en el opuesto, en una o
## varias filas. En un tablero apaisado van a oeste y este; en uno alargado, a sur (cerca de la
## cámara) y norte.
func _compute_spawns(n_players: int, n_enemies: int) -> void:
	var horizontal := W >= H
	player_spawns = _edge_positions(n_players, horizontal, true)
	enemy_spawns = _edge_positions(n_enemies, horizontal, false)
	player_yaw = -90.0 if horizontal else 0.0
	enemy_yaw = 90.0 if horizontal else 180.0


func _edge_positions(n: int, horizontal: bool, is_player: bool) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var length := H if horizontal else W
	var per_row := maxi(1, (length - 2) / 2)
	var row := 0
	var placed := 0
	while placed < n:
		var cnt := mini(per_row, n - placed)
		for k in cnt:
			var along := clampi(roundi((k + 0.5) * float(length) / cnt - 0.5) + (row % 2), 1, length - 2)
			var depth := 1 + row
			if horizontal:
				out.append(Vector2i(depth if is_player else W - 1 - depth, along))
			else:
				out.append(Vector2i(along, (H - 1 - depth) if is_player else depth))
		placed += cnt
		row += 1
	return out


## Genera los obstáculos de la misión. Reintenta hasta que todas las casillas libres queden
## conectadas (sin bolsillos cerrados ni unidades bloqueadas).
func _generate_cover_for(m: Dictionary) -> void:
	cover.clear()
	if m.get("clasico", false) and W == 14 and H == 9:
		_classic_cover()
		return
	var horizontal := W >= H
	var spawn_set := {}
	for p in player_spawns + enemy_spawns:
		spawn_set[p] = true
	var cells: Array[Vector2i] = []
	for x in W:
		for y in H:
			var along := x if horizontal else y
			var limit := W if horizontal else H
			if along < COVER_MARGIN or along >= limit - COVER_MARGIN or spawn_set.has(Vector2i(x, y)):
				continue  # las zonas de despliegue quedan despejadas
			cells.append(Vector2i(x, y))
	var full_n: int = int(m["altos"])
	var half_n: int = int(m["bajos"])
	for shrink in 3:  # si no hay un reparto conectado, se prueba con menos obstáculos
		var f := full_n >> shrink
		var h := half_n >> shrink
		f = mini(f, cells.size())
		h = mini(h, cells.size() - f)
		for attempt in 60:
			cover.clear()
			cells.shuffle()
			for i in f + h:
				cover[cells[i]] = 2 if i < f else 1
			if _is_connected():
				return
	cover.clear()


func _is_connected() -> bool:
	var start: Vector2i = player_spawns[0]
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in DIRS:
			var n: Vector2i = cur + d
			if seen.has(n) or not in_bounds(n) or cover.has(n):
				continue
			seen[n] = true
			queue.append(n)
	return seen.size() == W * H - cover.size()


func _realistic_assets_available() -> bool:
	return ResourceLoader.exists(REAL_DIR + "textures/aerial_sand_diff.jpg") \
		and ResourceLoader.exists(REAL_DIR + "models/wooden_crate_01/wooden_crate_01_1k.gltf")


## Material PBR (difuso + normal + AO/rugosidad/metal) con mapeo triplanar en el mundo:
## sirve sobre cualquier malla sin UVs. tile_m = metros que cubre una repetición.
func _pbr_material(tex_id: String, tile_m: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(REAL_DIR + "textures/%s_diff.jpg" % tex_id)
	m.normal_enabled = true
	m.normal_texture = load(REAL_DIR + "textures/%s_nor.jpg" % tex_id)
	var arm := load(REAL_DIR + "textures/%s_arm.jpg" % tex_id) as Texture2D
	m.ao_enabled = true
	m.ao_texture = arm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness_texture = arm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic_texture = arm
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / tile_m
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## Límites (AABB) de un modelo en su espacio local, sin necesidad de estar en el árbol.
func _bounds(n: Node, xf: Transform3D = Transform3D.IDENTITY) -> AABB:
	var res := AABB()
	var first := true
	for c in n.get_children():
		var cxf := xf
		if c is Node3D:
			cxf = xf * (c as Node3D).transform
		var sub := AABB()
		var has := false
		if c is MeshInstance3D:
			sub = cxf * (c as MeshInstance3D).get_aabb()
			has = true
		var inner := _bounds(c, cxf)
		if inner.size != Vector3.ZERO:
			sub = inner if not has else sub.merge(inner)
			has = true
		if has:
			res = sub if first else res.merge(sub)
			first = false
	return res


## Carga un prop de Poly Haven, lo centra con la base en el suelo y lo escala para que su lado
## horizontal más largo mida 'length' (o su altura 'height'). Guarda la altura final en meta "h".
func _load_prop(id: String, height: float = -1.0, length: float = -1.0) -> Node3D:
	var path := REAL_DIR + "models/%s/%s_1k.gltf" % [id, id]
	if not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var inst := scene.instantiate() as Node3D
	var bb := _bounds(inst)
	if bb.size == Vector3.ZERO:
		return null
	var s := 1.0
	if height > 0.0:
		s = height / bb.size.y
	elif length > 0.0:
		s = length / maxf(bb.size.x, bb.size.z)
	inst.scale = Vector3.ONE * s
	inst.position = Vector3(-(bb.position.x + bb.size.x / 2.0) * s, -bb.position.y * s,
		-(bb.position.z + bb.size.z / 2.0) * s)
	var holder := Node3D.new()
	holder.add_child(inst)
	holder.set_meta("h", bb.size.y * s)
	return holder


## Cobertura con props reales. level 2 = alta (≈1.4 m, bloquea la vista); 1 = baja (≈0.7 m).
func _cover_prop(level: int, base: Vector3) -> Node3D:
	var holder := Node3D.new()
	holder.position = base
	var y := 0.0
	if level == 2:
		match randi_range(0, 2):
			0:  # muro de concreto: dos barreras apiladas
				for i in 2:
					var b := _load_prop("concrete_road_barrier_02", -1.0, 0.94)
					if b == null:
						break
					b.position.y = y
					b.rotation_degrees.y = 180.0 * i + randf_range(-3.0, 3.0)
					y += float(b.get_meta("h"))
					holder.add_child(b)
			1:  # pila de cajas de madera, de cuatro niveles
				for i in 4:
					var c := _load_prop("wooden_crate_01", -1.0, 0.86)
					if c == null:
						break
					c.position.y = y
					c.rotation_degrees.y = 90.0 * (i % 2) + randf_range(-6.0, 6.0)
					y += float(c.get_meta("h"))
					holder.add_child(c)
			_:  # barrera de concreto con cajas encima
				var b2 := _load_prop("concrete_road_barrier_02", -1.0, 0.94)
				if b2 != null:
					holder.add_child(b2)
					y = float(b2.get_meta("h"))
					for i in 2:
						var c2 := _load_prop("wooden_crate_01", -1.0, 0.80)
						if c2 == null:
							break
						c2.position.y = y
						c2.rotation_degrees.y = 90.0 * i + randf_range(-8.0, 8.0)
						y += float(c2.get_meta("h"))
						holder.add_child(c2)
	else:
		match randi_range(0, 3):
			0:  # barrera de concreto baja
				var b3 := _load_prop("concrete_road_barrier_02", -1.0, 0.94)
				if b3 != null:
					b3.rotation_degrees.y = randf_range(-5.0, 5.0)
					holder.add_child(b3)
			1:  # dos barriles
				for off in [Vector3(-0.22, 0, -0.10), Vector3(0.22, 0, 0.12)]:
					var br := _load_prop("barrel_03", 0.72)
					if br == null:
						break
					br.position = off
					br.rotation_degrees.y = randf_range(0.0, 360.0)
					holder.add_child(br)
			2:  # dos cajas apiladas
				for i in 2:
					var c3 := _load_prop("wooden_crate_01", -1.0, 0.86)
					if c3 == null:
						break
					c3.position.y = y
					c3.rotation_degrees.y = 25.0 * i + randf_range(-6.0, 6.0)
					y += float(c3.get_meta("h"))
					holder.add_child(c3)
			_:  # tres bombonas de gas
				for off2 in [Vector3(-0.22, 0, 0.0), Vector3(0.18, 0, -0.18), Vector3(0.12, 0, 0.24)]:
					var pt := _load_prop("propane_tank", 0.66)
					if pt == null:
						break
					pt.position = off2
					pt.rotation_degrees.y = randf_range(0.0, 360.0)
					holder.add_child(pt)
	if holder.get_child_count() == 0:  # si falta algún modelo, una caja simple
		var hh := 1.4 if level == 2 else 0.7
		holder.add_child(_box(Vector3(0.9, hh, 0.9), Vector3(0, hh / 2.0, 0), Color(0.5, 0.45, 0.4)))
	return holder


## Carga un modelo .glb y lo instancia; devuelve null si no existe (se usa el respaldo).
func _load_model(file: String) -> Node3D:
	var path := MODEL_DIR + file
	if not ResourceLoader.exists(path):
		return null
	var res := load(path)
	if res is PackedScene:
		return res.instantiate() as Node3D
	return null


func _find_node_of_type(root_node: Node, type_name: String) -> Node:
	if root_node.get_class() == type_name:
		return root_node
	for c in root_node.get_children():
		var found := _find_node_of_type(c, type_name)
		if found != null:
			return found
	return null


func _rebuild_cover_meshes() -> void:
	for c in cover_root.get_children():
		c.queue_free()
	for p: Vector2i in cover:
		var base := _tile_to_world(p)
		if _realistic_assets_available():
			cover_root.add_child(_cover_prop(cover[p], base))
			continue
		var model := _load_model("cover_full.glb" if cover[p] == 2 else "cover_half.glb")
		if model != null:
			model.position = base
			model.rotation_degrees.y = randi_range(0, 3) * 90.0  # variedad visual
			cover_root.add_child(model)
		elif cover[p] == 2:
			cover_root.add_child(_box(Vector3(0.9, 1.8, 0.9), base + Vector3(0, 0.9, 0), Color(0.45, 0.46, 0.52)))
		else:
			cover_root.add_child(_box(Vector3(0.9, 0.7, 0.9), base + Vector3(0, 0.35, 0), Color(0.55, 0.4, 0.25)))


## Reproduce una animación del modelo si la unidad tiene (no hace nada con las formas de respaldo).
func _play(u: Unit, anim_name: String, blend: float = 0.12) -> void:
	if u.anim == null or not is_instance_valid(u.anim) or not u.anim.has_animation(anim_name):
		return
	_arm_ik_to(u, 0.0 if anim_name == "throw" else 1.0, 0.1)
	u.anim.play(anim_name, blend)


## Dirección (en casillas) de la cobertura contigua más alta, o (0, 0) si no hay.
func _cover_dir(u: Unit) -> Vector2i:
	return _cover_dir_at(u.pos)


## Igual que _cover_dir, pero para cualquier casilla.
func _cover_dir_at(pos: Vector2i) -> Vector2i:
	var best := Vector2i.ZERO
	var best_lv := 0
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var lv: int = cover.get(pos + d, 0)
		if lv > best_lv:
			best_lv = lv
			best = d
	return best


## Postura de reposo según el estado: agachado en cobertura > vigilancia > herido > de pie.
func _stance(u: Unit) -> String:
	if _cover_dir(u) != Vector2i.ZERO:
		return "crouch"
	if u.watch:
		return "watch"
	if u.hp * 3 <= u.max_hp:
		return "idle_hurt"
	return "idle"


## Pasa a la postura de reposo que toca, sin cortar una acción en curso (salvo force).
func _settle(u: Unit, blend: float = 0.3, force: bool = false) -> void:
	if u.anim == null or not is_instance_valid(u.anim) or not units.has(u):
		return
	var cur := u.anim.current_animation
	if not force and u.anim.is_playing() and ACTION_ANIMS.has(cur):
		return
	var want := _stance(u)
	if not u.anim.has_animation(want):
		want = "idle"
	if cur == want and u.anim.is_playing():
		return
	_arm_ik_to(u, 1.0, 0.2)
	u.anim.play(want, blend)


## Gira al soldado hacia la cobertura contigua (como quien se resguarda tras ella).
func _face_cover(u: Unit, instant: bool = false) -> void:
	var d := _cover_dir(u)
	if d == Vector2i.ZERO or u.node == null:
		return
	var yaw := atan2(-float(d.x), -float(d.y))  # el frente del modelo es -Z
	if instant:
		u.node.rotation.y = yaw
		return
	var tw := create_tween()
	tw.tween_property(u.node, "rotation:y", u.node.rotation.y + angle_difference(u.node.rotation.y, yaw), 0.25)


## Reacción al impacto: sacudida, pequeño empujón alejándose del tirador y destello rojo.
func _react_hit(tgt: Unit, from: Vector3) -> void:
	_flash_unit(tgt)
	audio.play_at("hit_body", tgt.node.global_position + Vector3(0, 1.0, 0), -2.0)
	audio.pain(tgt.node.global_position + Vector3(0, 1.4, 0), _voice_pitch(tgt))
	_blood_burst(tgt.node.global_position + Vector3(0, 1.0, 0), _away(tgt, from), 14, 0.8)
	if tgt.model == null:
		return
	var away := tgt.node.global_position - from
	away.y = 0.0
	if away.length() > 0.01:
		var local := tgt.node.global_transform.basis.inverse() * (away.normalized() * 0.14)
		var tw := create_tween()
		tw.tween_property(tgt.model, "position", local, 0.06)
		tw.tween_property(tgt.model, "position", Vector3.ZERO, 0.22)
	if tgt.anim != null and tgt.anim.has_animation("hit"):
		_play(tgt, "crouch_hit" if _stance(tgt) == "crouch" else "hit", 0.04)


func _flash_unit(u: Unit) -> void:
	if u.model == null:
		return
	var overlay := _glow_mat(Color(1.0, 0.15, 0.1), 0.55)
	var meshes := u.model.find_children("*", "MeshInstance3D", true, false)
	for m: MeshInstance3D in meshes:
		m.material_overlay = overlay
	await get_tree().create_timer(0.12, false).timeout
	for m: MeshInstance3D in meshes:
		if is_instance_valid(m):
			m.material_overlay = null


## Fogonazo: un cono corto de fuego en la dirección del tiro y un destello de luz que alumbra el entorno.
func _muzzle_flash(u: Unit, dir: Vector3 = Vector3.ZERO) -> void:
	var pos := _muzzle(u)
	if dir == Vector3.ZERO:
		dir = -u.node.global_transform.basis.z
	var fx: Dictionary = WEAPON_FX.get(u.weapon, WEAPON_FX["Lancer"])
	var root := Node3D.new()
	root.position = pos
	root.basis = Basis.looking_at(dir, Vector3.UP)
	add_child(root)
	for k in 2:  # cono exterior (naranja) e interior (blanco caliente)
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.05 if k == 0 else 0.028
		cm.height = 0.30 if k == 0 else 0.20
		cm.radial_segments = 8
		cm.rings = 1
		cone.mesh = cm
		cone.material_override = _tracer_mat(fx["color"] if k == 0 else Color(1, 1, 0.9), 0.9, 3.0)
		cone.basis = Basis(Vector3.RIGHT, -PI / 2.0)  # la punta apunta hacia -Z (el frente)
		cone.position = Vector3(0, 0, -cm.height / 2.0)
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(cone)
	root.rotate_object_local(Vector3(0, 0, 1), randf() * TAU)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.4)
	light.light_energy = 2.2
	light.omni_range = 3.5
	light.shadow_enabled = false
	root.add_child(light)
	var tw := create_tween()
	tw.tween_property(root, "scale", Vector3(0.35, 0.35, 0.6), 0.07)
	tw.parallel().tween_property(light, "light_energy", 0.0, 0.07)
	tw.tween_callback(root.queue_free)


func _tracer_mat(color: Color, alpha: float, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


## Una bala trazadora: núcleo diminuto muy brillante y una estela fina que se alarga tras ella.
func _bullet(from: Vector3, to: Vector3, fx: Dictionary, jitter: float = 0.0) -> void:
	var dist := from.distance_to(to)
	if dist < 0.05:
		return
	var dir := (to - from).normalized()
	var root := Node3D.new()
	root.position = from
	root.basis = Basis.looking_at(dir, Vector3.UP)
	add_child(root)
	var core := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = fx["r"]
	cm.bottom_radius = fx["r"]
	cm.height = fx["len"]
	cm.radial_segments = 6
	cm.rings = 1
	core.mesh = cm
	core.material_override = _tracer_mat(Color(1.0, 0.97, 0.8), 1.0, 5.0)
	core.basis = Basis(Vector3.RIGHT, PI / 2.0)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(core)
	# Estela: cilindro de 1 m de largo que nace en la bala y se extiende hacia atrás.
	var trail_pivot := Node3D.new()
	root.add_child(trail_pivot)
	var trail := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = fx["r"] * 0.45
	tm.bottom_radius = fx["r"] * 0.45
	tm.height = 1.0
	tm.radial_segments = 5
	tm.rings = 1
	trail.mesh = tm
	trail.material_override = _tracer_mat(fx["color"], 0.45, 2.5)
	trail.basis = Basis(Vector3.RIGHT, PI / 2.0)
	trail.position = Vector3(0, 0, 0.5)  # hacia atrás (+Z local)
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail_pivot.add_child(trail)
	trail_pivot.scale = Vector3(1, 1, 0.05)
	var t := clampf(dist / float(fx["speed"]), 0.035, 0.25)
	var tw := create_tween()
	tw.tween_property(root, "position", to, t)
	tw.parallel().tween_property(trail_pivot, "scale:z", minf(1.6, dist * 0.6), t * 0.6)
	await tw.finished
	# Al llegar, la estela se desvanece rápido.
	var fade := create_tween()
	fade.tween_property(trail_pivot, "scale:z", 0.02, 0.06)
	fade.parallel().tween_property(core, "scale", Vector3(0.1, 0.1, 0.1), 0.02)
	fade.tween_callback(root.queue_free)


## Chispas del rebote de una bala que falla y da en el suelo.
func _spark_burst(pos: Vector3) -> void:
	var p := CPUParticles3D.new()
	var m := SphereMesh.new()
	m.radius = 0.012
	m.height = 0.024
	m.radial_segments = 5
	m.rings = 2
	m.material = _tracer_mat(Color(1.0, 0.8, 0.3), 1.0, 4.0)
	p.mesh = m
	p.amount = 9
	p.lifetime = 0.35
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 55.0
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 3.2
	p.gravity = Vector3(0, -10.0, 0)
	p.position = pos
	add_child(p)
	p.emitting = true
	get_tree().create_timer(0.6, false).timeout.connect(p.queue_free)
	var dust := CPUParticles3D.new()  # polvo que levanta el impacto
	var dm := SphereMesh.new()
	dm.radius = 0.06
	dm.height = 0.12
	dm.radial_segments = 6
	dm.rings = 3
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.62, 0.5, 0.38, 0.5)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.material = dmat
	dust.mesh = dm
	dust.amount = 5
	dust.lifetime = 0.55
	dust.one_shot = true
	dust.explosiveness = 1.0
	dust.direction = Vector3.UP
	dust.spread = 40.0
	dust.initial_velocity_min = 0.4
	dust.initial_velocity_max = 1.0
	dust.gravity = Vector3(0, 0.3, 0)
	dust.scale_amount_min = 0.7
	dust.scale_amount_max = 1.6
	dust.position = pos
	add_child(dust)
	dust.emitting = true
	get_tree().create_timer(0.9, false).timeout.connect(dust.queue_free)


## Dispara el proyectil del arma de `att` hacia `to` (la escopeta lanza varios perdigones).
func _fire_projectile(att: Unit, from: Vector3, to: Vector3, hit: bool) -> void:
	var fx: Dictionary = WEAPON_FX.get(att.weapon, WEAPON_FX["Lancer"])
	var dir := (to - from).normalized()
	var pellets: int = fx["pellets"]
	var last: Callable
	for i in pellets:
		var end := to
		if pellets > 1:
			end += Vector3(randf_range(-0.35, 0.35), randf_range(-0.3, 0.3), randf_range(-0.35, 0.35))
		if not hit:
			end += dir * 2.0
			end.y = 0.03  # el tiro fallado rebota en el suelo
		if i == pellets - 1:
			last = _bullet.bind(from, end, fx)
		else:
			_bullet(from, end, fx)
	await last.call()
	if not hit:
		var ground := to + dir * 2.0
		_spark_burst(Vector3(ground.x, 0.03, ground.z))
		audio.play_at("ricochet", Vector3(ground.x, 0.03, ground.z), -4.0)


## Estadísticas finales de una clase con un arma equipada.
func _final_stats(cls: String, weapon: String) -> Dictionary:
	var c: Dictionary = CLS[cls]
	var w: Dictionary = WEAPONS[weapon]
	return {
		"hp": c["hp"],
		"aim": clampi(c["aim"] + w["aim"], 10, 95),
		"dmg": maxi(1, c["dmg"] + w["dmg"]),
		"rng": maxi(3, c["rng"] + w["rng"]),
		"move": maxi(3, c["move"] + w["move"]),
	}


func _make_unit(cls: String, weapon: String, pos: Vector2i, nm: String, team: int = 0, hp_mod: int = 0) -> Unit:
	var c: Dictionary = CLS[cls]
	var st := _final_stats(cls, weapon)
	var hp := maxi(2, st["hp"] + hp_mod)
	var u := Unit.new(nm, cls, team, pos, hp, st["aim"], st["dmg"], st["rng"])
	u.move_range = st["move"]
	u.skill = c["skill"]
	u.weapon = weapon
	return u


## Sortea la escuadra enemiga con las mismas clases y armas que el jugador,
## respetando los topes de ENEMY_CAPS. Devuelve una lista de {"cls", "weapon"}.
func _random_enemy_roster(count: int) -> Array[Dictionary]:
	var roster: Array[Dictionary] = []
	var used := {}
	while roster.size() < count:
		var cn: String = CLASS_ORDER[randi() % CLASS_ORDER.size()]
		if used.get(cn, 0) >= ENEMY_CAPS[cn]:
			continue
		used[cn] = used.get(cn, 0) + 1
		roster.append({"cls": cn, "weapon": WEAPON_ORDER[randi() % WEAPON_ORDER.size()]})
	return roster


func _spawn_node(u: Unit) -> void:
	var n := Node3D.new()
	# Primero los soldados realistas (IA); si faltan, los de bloques; si faltan, formas simples.
	var side := "soldier_" if u.team == 0 else "enemy_"
	var model := _load_model("ai_" + side + u.cls.to_lower() + ".glb")
	if model == null:
		model = _load_model(side + u.cls.to_lower() + ".glb")
	if model != null:
		_attach_model(u, n, model)
	else:
		_build_fallback_body(u, n)
	var lb := Label3D.new()
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.pixel_size = 0.005
	lb.font_size = 48
	lb.outline_size = 12
	lb.position = Vector3(0, 2.0, 0)
	n.add_child(lb)
	n.position = _tile_to_world(u.pos)
	# El frente del modelo es -Z: el jugador mira al este y el enemigo al oeste.
	n.rotation_degrees.y = player_yaw if u.team == 0 else enemy_yaw
	add_child(n)
	u.node = n
	u.label = lb
	_face_cover(u, true)


func _attach_model(u: Unit, n: Node3D, model: Node3D) -> void:
	if CLASS_SCALE.has(u.cls):
		model.scale = CLASS_SCALE[u.cls]
	n.add_child(model)
	u.model = model
	# El arma es un modelo aparte, montado en la mano (sigue el retroceso del hueso).
	var mount := model.find_child("WeaponMount", true, false) as Node3D
	if mount != null:
		var wpn := _load_model("ai_weapon_%s.glb" % u.weapon.to_lower())  # realista (IA), si existe
		if wpn == null:
			wpn = _load_model("weapon_%s.glb" % u.weapon.to_lower())
		if wpn != null:
			mount.add_child(wpn)
			u.muzzle_node = wpn.find_child("Muzzle", true, false) as Node3D
			_setup_arm_ik(u, model, mount, wpn)
		else:
			mount.add_child(_box(Vector3(0.07, 0.5, 0.1), Vector3(0, 0.25, 0), Color(0.12, 0.12, 0.14)))
	var ap := _find_node_of_type(model, "AnimationPlayer") as AnimationPlayer
	if ap == null:
		return
	u.anim = ap
	for an in LOOPING_ANIMS:
		if ap.has_animation(an):
			ap.get_animation(an).loop_mode = Animation.LOOP_LINEAR
	ap.animation_finished.connect(func(_n: StringName) -> void: _settle(u, 0.25, true))
	var start := _stance(u)
	if ap.has_animation(start):
		ap.play(start)
		ap.seek(randf() * ap.current_animation_length, true)  # que no respiren todos a la vez


## Dónde va la mano de apoyo (izquierda) en cada arma: metros hacia la boca desde la empuñadura, y
## cuánto más abajo (toma el guardamanos por debajo). La pistola se toma con las dos manos juntas.
const SUPPORT_GRIP := {"Lancer": [0.26, 0.035], "Escopeta": [0.21, 0.045], "Longshot": [0.27, 0.035],
	"Hammerburst": [0.24, 0.035], "Pistola": [0.035, 0.03]}
## El arma se lleva del lado derecho del pecho, no al centro (espacio del esqueleto: -X es la derecha
## del soldado, +Y arriba, -Z adelante).
const WEAPON_CARRY := Vector3(-0.02, 0.07, 0.07)
## Hacia dónde apuntan los codos (espacio del esqueleto): abajo y afuera.
const ELBOW_POLE := {"R": Vector3(-0.62, 0.62, 0.20), "L": Vector3(0.60, 0.62, -0.05)}
## Centro de cada mano de la malla con el modelo en reposo (espacio del esqueleto). Las manos no están
## sobre la línea del antebrazo; lo mide tools/hand_rest.py (igual en todos los soldados de IA).
const HAND_REST := {"R": Vector3(-0.2909, 0.6348, -0.1532), "L": Vector3(0.2869, 0.6371, -0.1591)}


## Coloca el arma del lado derecho y hace que las dos manos la tomen (cinemática inversa de dos
## huesos por brazo que lleva la mano real de la malla a su punto, ver arm_ik.gd).
func _setup_arm_ik(u: Unit, model: Node3D, mount: Node3D, wpn: Node3D) -> void:
	var sk := _find_node_of_type(model, "Skeleton3D") as Skeleton3D
	if sk == null or sk.find_bone("arm_up.R") < 0 or sk.find_bone("gun") < 0:
		return
	# Arma al lado derecho del pecho (desplazamiento expresado en el espacio del hueso del arma).
	var gun_rest := sk.get_bone_global_rest(sk.find_bone("gun"))
	mount.position += gun_rest.basis.inverse() * WEAPON_CARRY
	# Puntos donde van las manos, pegados al arma (se mueven con ella en cada animación).
	var sup: Array = SUPPORT_GRIP.get(u.weapon, [0.28, 0.035])
	var hand_r := Node3D.new()
	hand_r.name = "ManoDerecha"
	hand_r.position = Vector3(0, -0.035, 0.0)
	wpn.add_child(hand_r)
	var hand_l := Node3D.new()
	hand_l.name = "ManoIzquierda"
	hand_l.position = Vector3(0.0 if u.weapon != "Pistola" else 0.015, -float(sup[1]), -float(sup[0]))
	wpn.add_child(hand_l)
	# Polos de los codos, atados al torso para que acompañen su inclinación.
	var spine_att := BoneAttachment3D.new()
	spine_att.bone_name = "spine"
	sk.add_child(spine_att)
	var spine_rest := sk.get_bone_global_rest(sk.find_bone("spine"))
	var poles := {}
	for side in ["R", "L"]:
		var pole := Node3D.new()
		pole.name = "Codo" + side
		pole.position = spine_rest.affine_inverse() * (ELBOW_POLE[side] as Vector3)
		spine_att.add_child(pole)
		poles[side] = pole
	var ik: SkeletonModifier3D = preload("res://arm_ik.gd").new()
	ik.name = "BrazosAlArma"
	sk.add_child(ik)
	var targets := {"R": hand_r, "L": hand_l}
	for side in ["R", "L"]:
		ik.add_arm(sk, "arm_up." + side, "arm_lo." + side, HAND_REST[side], targets[side], poles[side])
	u.arm_ik = ik


## Suelta (0) o vuelve a tomar (1) el arma con las dos manos, con un fundido corto.
func _arm_ik_to(u: Unit, value: float, time: float = 0.15) -> void:
	if u.arm_ik == null or not is_instance_valid(u.arm_ik):
		return
	var tw := create_tween()
	tw.tween_property(u.arm_ik, "influence", value, time)


## Formas simples usadas cuando no hay modelo 3D.
func _build_fallback_body(u: Unit, n: Node3D) -> void:
	var body := MeshInstance3D.new()
	var gun_len := 0.45
	if u.team == 0:
		var cm := CapsuleMesh.new()
		cm.radius = 0.38 if u.cls == "Pesado" else 0.3
		cm.height = 1.5 if u.cls == "Francotirador" else (1.4 if u.cls == "Pesado" else 1.3)
		body.mesh = cm
		body.position.y = cm.height / 2.0
		var c: Dictionary = CLS[u.cls]
		body.material_override = _mat(c["color"])
		var w: Dictionary = WEAPONS[u.weapon]
		gun_len = w["gun"]
	else:
		# Los enemigos son cajas rojas; el tinte y el tamaño delatan su clase.
		var bm := BoxMesh.new()
		var sz := Vector3(0.6, 1.2, 0.6)
		match u.cls:
			"Pesado":
				sz = Vector3(0.8, 1.3, 0.8)
			"Francotirador":
				sz = Vector3(0.5, 1.5, 0.5)
			"Explorador":
				sz = Vector3(0.5, 1.1, 0.5)
		bm.size = sz
		body.mesh = bm
		body.position.y = sz.y / 2.0
		var cc: Dictionary = CLS[u.cls]
		var tint: Color = cc["color"]
		body.material_override = _mat(Color(0.9, 0.2, 0.2).lerp(tint, 0.35))
		var ew: Dictionary = WEAPONS[u.weapon]
		gun_len = ew["gun"]
	n.add_child(body)
	# Arma (apunta hacia -Z, que es el frente tras look_at)
	n.add_child(_box(Vector3(0.1, 0.1, gun_len), Vector3(0.25, 0.9, -gun_len / 2.0 - 0.15), Color(0.1, 0.1, 0.1)))


## Fondo con relieve y borde para los cuatro estados del botón (si no, casi no se ve sobre el mapa).
func _style_button(b: Button) -> void:
	var fills := {"normal": Color(0.13, 0.15, 0.20, 0.55), "hover": Color(0.20, 0.28, 0.40, 0.75),
		"pressed": Color(0.27, 0.38, 0.55, 0.85), "disabled": Color(0.10, 0.11, 0.13, 0.45)}
	for st in fills:
		var sb := StyleBoxFlat.new()
		sb.bg_color = fills[st]
		sb.set_corner_radius_all(6)
		sb.set_border_width_all(1)
		sb.border_color = Color(0.42, 0.58, 0.80, 0.22 if st == "disabled" else 0.60)
		sb.set_content_margin_all(8)
		b.add_theme_stylebox_override(st, sb)
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(0, 0, 0, 0)
	focus.set_corner_radius_all(6)
	focus.set_border_width_all(2)
	focus.border_color = Color(0.85, 0.92, 1.0, 0.95)
	b.add_theme_stylebox_override("focus", focus)


func _make_button(text: String, w: float = 200.0) -> Button:
	var b := Button.new()
	_style_button(b)
	b.text = text
	b.custom_minimum_size = Vector2(w, 40)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(func() -> void: audio.play("ui_click", -6.0))
	return b


func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	add_child(hud_layer)
	hud_msg = Label.new()
	hud_msg.position = Vector2(14, 8)
	hud_msg.add_theme_font_size_override("font_size", 22)
	hud_msg.add_theme_constant_override("outline_size", 6)
	hud_msg.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	hud_layer.add_child(hud_msg)
	hud_info = Label.new()
	hud_info.position = Vector2(14, 44)
	hud_info.add_theme_font_size_override("font_size", 16)
	hud_info.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	hud_info.add_theme_constant_override("outline_size", 5)
	hud_info.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	hud_layer.add_child(hud_info)
	var bottom := VBoxContainer.new()  # botones + ayuda, pegados al borde inferior izquierdo
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_theme_constant_override("separation", 6)
	hud_layer.add_child(bottom)
	var bar := HBoxContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_constant_override("separation", 10)
	bottom.add_child(bar)
	btn_end = _make_button("Fin de turno [Espacio]", 220)
	btn_end.pressed.connect(_on_end_pressed)
	bar.add_child(btn_end)
	var help := Label.new()
	help.text = "Clic der. / Tab: rueda de acciones | Clic: seleccionar/mover/disparar | 1: habilidad | 2: vigilancia | ESC: menú | Botón central: rotar | Arrastrar: mover cámara | Rueda: zoom | F: centrar | F11: pantalla completa | R: reiniciar"
	help.add_theme_font_size_override("font_size", 13)
	help.add_theme_color_override("font_color", Color(0.88, 0.88, 0.88))
	help.add_theme_constant_override("outline_size", 5)
	help.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	bottom.add_child(help)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 12)
	btn_menu = _make_button("Menú  [ESC]", 140)
	btn_menu.pressed.connect(func() -> void: _open_pause())
	hud_layer.add_child(btn_menu)
	btn_menu.anchor_left = 1.0
	btn_menu.anchor_right = 1.0
	btn_menu.offset_left = -152.0
	btn_menu.offset_right = -12.0
	btn_menu.offset_top = 12.0
	btn_menu.offset_bottom = 54.0
	btn_menu.grow_horizontal = Control.GROW_DIRECTION_BEGIN


## Capa del menú de escuadra; su contenido se reconstruye cada vez (según la misión elegida).
func _init_menu_layer() -> void:
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 10
	menu_layer.visible = false
	add_child(menu_layer)


## m = misión que pide elegir escuadra; {} = escaramuza libre (3 soldados, mapa aleatorio).
func _squad_back() -> void:
	if squad_mission.is_empty():
		_show_title()
	else:
		_show_missions()


func _show_squad_menu(m: Dictionary) -> void:
	squad_mission = m
	var skirmish := m.is_empty()
	var n: int = SQUAD_SIZE if skirmish else int(m["tam"])
	while squad_choice.size() < n:
		squad_choice.append(squad_choice.size() % CLASS_ORDER.size())
	while weapon_choice.size() < n:
		weapon_choice.append(0)
	_build_squad_menu(n, skirmish)
	title_layer.visible = false
	mission_layer.visible = false
	menu_layer.visible = true


func _build_squad_menu(n: int, skirmish: bool) -> void:
	for c in menu_layer.get_children():
		c.queue_free()
	menu_descs.clear()
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.9)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(center)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(1100, 0)
	vb.add_theme_constant_override("separation", 14)
	center.add_child(vb)
	var title := Label.new()
	title.text = "ESCARAMUZA LIBRE" if skirmish else str(squad_mission["nombre"]).to_upper()
	title.add_theme_font_size_override("font_size", 34)
	vb.add_child(title)
	var sub := Label.new()
	if skirmish:
		sub.text = "Elige la clase y el arma de cada uno de tus %d soldados (puedes repetir)." % n
	else:
		var dn: String = DIFFICULTY[int(squad_mission["dificultad"])]["name"]
		sub.text = "%s · tablero %d×%d · dificultad %s · %d enemigos.  Elige la clase y el arma de tus %d soldados." % [
			squad_mission["escenario"], squad_mission["w"], squad_mission["h"], dn, (squad_mission["enemigos"] as Array).size(), n]
	sub.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	vb.add_child(sub)
	for i in n:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		vb.add_child(row)
		var ob := OptionButton.new()
		ob.custom_minimum_size = Vector2(170, 44)
		ob.add_theme_font_size_override("font_size", 18)
		for cn in CLASS_ORDER:
			ob.add_item(cn)
		ob.selected = squad_choice[i]
		ob.item_selected.connect(_on_class_picked.bind(i))
		ob.tooltip_text = "Clase"
		row.add_child(ob)
		var wb := OptionButton.new()
		wb.custom_minimum_size = Vector2(160, 44)
		wb.add_theme_font_size_override("font_size", 18)
		for wn in WEAPON_ORDER:
			wb.add_item(wn)
		wb.selected = weapon_choice[i]
		wb.item_selected.connect(_on_weapon_picked.bind(i))
		wb.tooltip_text = "Arma"
		row.add_child(wb)
		var desc := Label.new()
		desc.custom_minimum_size = Vector2(700, 0)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 15 if n <= 4 else 13)
		row.add_child(desc)
		menu_descs.append(desc)
		_update_menu_desc(i)
	if skirmish:
		var map_row := HBoxContainer.new()
		map_row.add_theme_constant_override("separation", 14)
		vb.add_child(map_row)
		var map_lbl := Label.new()
		map_lbl.text = "Obstáculos del mapa:"
		map_lbl.add_theme_font_size_override("font_size", 18)
		map_row.add_child(map_lbl)
		var db := OptionButton.new()
		db.custom_minimum_size = Vector2(190, 44)
		db.add_theme_font_size_override("font_size", 18)
		for dn2 in DENSITY_NAMES:
			db.add_item(dn2)
		db.selected = density_choice
		db.item_selected.connect(func(idx: int) -> void: density_choice = idx)
		db.tooltip_text = "Los obstáculos aleatorios cambian en cada misión."
		map_row.add_child(db)
		var map_hint := Label.new()
		map_hint.text = "(aleatorios: se generan de nuevo en cada misión)"
		map_hint.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		map_row.add_child(map_hint)
		var diff_row := HBoxContainer.new()
		diff_row.add_theme_constant_override("separation", 14)
		vb.add_child(diff_row)
		var diff_lbl := Label.new()
		diff_lbl.text = "Dificultad:"
		diff_lbl.add_theme_font_size_override("font_size", 18)
		diff_row.add_child(diff_lbl)
		var dfb := OptionButton.new()
		dfb.custom_minimum_size = Vector2(190, 44)
		dfb.add_theme_font_size_override("font_size", 18)
		for d in DIFFICULTY:
			dfb.add_item(d["name"])
		dfb.selected = difficulty_choice
		diff_row.add_child(dfb)
		var diff_desc := Label.new()
		diff_desc.custom_minimum_size = Vector2(700, 0)
		diff_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		diff_desc.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
		diff_desc.text = DIFFICULTY[difficulty_choice]["desc"]
		diff_row.add_child(diff_desc)
		dfb.item_selected.connect(func(idx: int) -> void:
			difficulty_choice = idx
			diff_desc.text = DIFFICULTY[idx]["desc"])
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 14)
	brow.add_child(_make_button("Atrás", 140))
	(brow.get_child(0) as Button).pressed.connect(_squad_back)
	var start := _make_button("COMENZAR MISIÓN", 260)
	start.add_theme_font_size_override("font_size", 22)
	start.custom_minimum_size = Vector2(260, 56)
	start.pressed.connect(_on_squad_start)
	brow.add_child(start)
	vb.add_child(brow)


func _on_class_picked(index: int, slot: int) -> void:
	squad_choice[slot] = index
	_update_menu_desc(slot)


func _on_weapon_picked(index: int, slot: int) -> void:
	weapon_choice[slot] = index
	_update_menu_desc(slot)


func _update_menu_desc(slot: int) -> void:
	var cn: String = CLASS_ORDER[squad_choice[slot]]
	var wn: String = WEAPON_ORDER[weapon_choice[slot]]
	var c: Dictionary = CLS[cn]
	var w: Dictionary = WEAPONS[wn]
	var s: Dictionary = SKILLS[c["skill"]]
	var st := _final_stats(cn, wn)
	menu_descs[slot].text = "HP %d | Puntería %d | Daño %d | Alcance %d | Movimiento %d  (con %s)\n%s\n%s: %s" % [
		st["hp"], st["aim"], st["dmg"], st["rng"], st["move"], wn, w["desc"], s["name"], s["desc"]]


func _on_squad_start() -> void:
	if squad_mission.is_empty():
		current_mission = {}  # escaramuza: se arma con las elecciones de este menú
		_start_mission(false)
		return
	var m := squad_mission.duplicate(true)
	var squad: Array = []
	var counts := {}
	for i in int(m["tam"]):
		var cn: String = CLASS_ORDER[squad_choice[i]]
		counts[cn] = counts.get(cn, 0) + 1
		var base: String = CLS[cn]["base"]
		squad.append({"nombre": base if counts[cn] == 1 else "%s %d" % [base, counts[cn]], "cls": cn, "weapon": WEAPON_ORDER[weapon_choice[i]]})
	m["cuadrilla"] = squad
	current_mission = m
	_start_mission(false)


# ---------- Misiones (archivos JSON) ----------
# Cada misión es un .json en res://missions (incluidas con el juego) o en user://missions (las tuyas).
# Campos: id, nombreMision, escenario, historia, objetivo, tableroWidth, tableroHeight, dificultad,
# obstaculos {altos, bajos | clasico}, cuadrilla [{nombre, clase, arma}] (vacía = el jugador elige,
# con tamanoCuadrilla), enemigos [{clase, arma, cantidad}].

func _fold(s: String) -> String:
	return s.strip_edges().to_lower().replace("á", "a").replace("é", "e").replace("í", "i").replace("ó", "o").replace("ú", "u")


## Devuelve la opción de la lista que coincide con 'value' (sin distinguir mayúsculas ni tildes) o "".
func _match_name(value: Variant, options: Array) -> String:
	var v := _fold(str(value))
	for o in options:
		if _fold(str(o)) == v:
			return str(o)
	return ""


func _to_int(v: Variant, fallback: int) -> int:
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return int(v)
	if typeof(v) == TYPE_STRING and (v as String).is_valid_int():
		return (v as String).to_int()
	return fallback


func _read_json_file(path: String) -> Variant:
	if FileAccess.file_exists(path):
		return JSON.parse_string(FileAccess.get_file_as_string(path))
	if ResourceLoader.exists(path):  # en un juego exportado el .json viene como recurso importado
		var res := load(path)
		if res is JSON:
			return (res as JSON).data
	return null


func _load_missions() -> void:
	missions.clear()
	DirAccess.make_dir_recursive_absolute("user://missions")  # para que puedas dejar tus propias misiones
	for dir_path in MISSION_DIRS:
		var origin := "incluida" if dir_path.begins_with("res://") else "personalizada"
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		var files: Array = []
		for f in d.get_files():
			if f.ends_with(".json"):
				files.append(f)
		files.sort()
		for f in files:
			var path := dir_path.path_join(f)
			var data: Variant = _read_json_file(path)
			var text := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
			var mm: Dictionary
			if typeof(data) != TYPE_DICTIONARY:
				mm = {"file": f, "nombre": f, "valida": false, "origen": origin, "raw": {},
					"errores": ["el archivo no es un JSON válido (se esperaba un objeto { ... })"]}
			else:
				mm = _normalize_mission(data, f, origin)
			mm["texto"] = text  # el texto original, para mostrarlo tal cual
			missions.append(mm)


## Valida el JSON y lo convierte al formato interno. Cualquier error deja la misión como inválida,
## con la lista de problemas a la vista en la pantalla de misiones.
func _normalize_mission(raw: Dictionary, file: String, origin: String) -> Dictionary:
	var errs: Array[String] = []
	var m := {"file": file, "origen": origin, "raw": raw}
	m["id"] = str(raw.get("id", ""))
	if m["id"] == "":
		errs.append("falta 'id' (un GUID único)")
	m["nombre"] = str(raw.get("nombreMision", ""))
	if m["nombre"] == "":
		errs.append("falta 'nombreMision'")
		m["nombre"] = file
	var scn := _match_name(raw.get("escenario", "Desierto"), SCENARIOS.keys())
	if scn == "":
		errs.append("escenario desconocido '%s' (opciones: %s)" % [raw.get("escenario"), ", ".join(SCENARIOS.keys())])
		scn = "Desierto"
	m["escenario"] = scn
	m["historia"] = str(raw.get("historia", ""))
	m["epilogo"] = str(raw.get("epilogo", ""))
	m["objetivo"] = str(raw.get("objetivo", "Elimina a todos los enemigos."))
	var w := _to_int(raw.get("tableroWidth", 0), 0)
	var h := _to_int(raw.get("tableroHeight", 0), 0)
	if w < MIN_BOARD or w > MAX_BOARD:
		errs.append("'tableroWidth' debe estar entre %d y %d" % [MIN_BOARD, MAX_BOARD])
	if h < MIN_BOARD or h > MAX_BOARD:
		errs.append("'tableroHeight' debe estar entre %d y %d" % [MIN_BOARD, MAX_BOARD])
	m["w"] = clampi(w, MIN_BOARD, MAX_BOARD)
	m["h"] = clampi(h, MIN_BOARD, MAX_BOARD)
	# Dificultad: nombre (Fácil, Normal, Difícil) o número 0-2
	var di := 1
	var dv: Variant = raw.get("dificultad", "Normal")
	if typeof(dv) == TYPE_STRING:
		di = -1
		for i in DIFFICULTY.size():
			if _fold(DIFFICULTY[i]["name"]) == _fold(dv):
				di = i
		if di < 0:
			errs.append("'dificultad' debe ser Fácil, Normal o Difícil")
			di = 1
	elif typeof(dv) == TYPE_INT or typeof(dv) == TYPE_FLOAT:
		di = clampi(int(dv), 0, DIFFICULTY.size() - 1)
	m["dificultad"] = di
	# Obstáculos
	var ob: Variant = raw.get("obstaculos", {})
	if typeof(ob) != TYPE_DICTIONARY:
		errs.append("'obstaculos' debe ser un objeto { \"altos\": n, \"bajos\": n }")
		ob = {}
	m["clasico"] = bool(ob.get("clasico", false))
	m["altos"] = maxi(0, _to_int(ob.get("altos", 6), 6))
	m["bajos"] = maxi(0, _to_int(ob.get("bajos", 8), 8))
	var cap := int(m["w"] * m["h"] * 0.22)
	if int(m["altos"]) + int(m["bajos"]) > cap:
		errs.append("demasiados obstáculos para este tablero (máximo %d)" % cap)
	# Cuadrilla (vacía = el jugador elige) y enemigos
	var squad := _parse_units(raw.get("cuadrilla", []), "cuadrilla", errs, false)
	var foes := _parse_units(raw.get("enemigos", []), "enemigos", errs, true)
	if foes.is_empty() and errs.is_empty():
		errs.append("'enemigos' está vacío")
	m["cuadrilla"] = squad
	m["enemigos"] = foes
	m["tam"] = clampi(_to_int(raw.get("tamanoCuadrilla", 3), 3), 1, 8)
	var n_players: int = squad.size() if not squad.is_empty() else int(m["tam"])
	if n_players > MAX_UNITS or foes.size() > MAX_UNITS:
		errs.append("máximo %d unidades por bando" % MAX_UNITS)
	else:
		# ¿caben las filas de despliegue de los dos bandos con espacio libre en el medio?
		var horizontal: bool = int(m["w"]) >= int(m["h"])
		var per_row := maxi(1, ((int(m["h"]) if horizontal else int(m["w"])) - 2) / 2)
		var rows := ceili(n_players / float(per_row)) + ceili(foes.size() / float(per_row))
		if rows + 2 * COVER_MARGIN > (int(m["w"]) if horizontal else int(m["h"])):
			errs.append("hay demasiadas unidades para un tablero tan pequeño")
	m["errores"] = errs
	m["valida"] = errs.is_empty()
	return m


## Convierte la lista de unidades del JSON ({clase, arma, cantidad, nombre}) al formato interno.
func _parse_units(list: Variant, field: String, errs: Array[String], expand: bool) -> Array:
	var out: Array = []
	if typeof(list) != TYPE_ARRAY:
		errs.append("'%s' debe ser una lista" % field)
		return out
	var counts := {}
	for i in (list as Array).size():
		var e: Variant = list[i]
		if typeof(e) != TYPE_DICTIONARY:
			errs.append("%s[%d] debe ser un objeto { \"clase\": ..., \"arma\": ... }" % [field, i])
			continue
		var cls := _match_name(e.get("clase", ""), CLASS_ORDER)
		if cls == "":
			errs.append("%s[%d]: clase desconocida '%s' (opciones: %s)" % [field, i, e.get("clase", ""), ", ".join(CLASS_ORDER)])
			continue
		var weapon := _match_name(e.get("arma", "Lancer"), WEAPON_ORDER)
		if weapon == "":
			errs.append("%s[%d]: arma desconocida '%s' (opciones: %s)" % [field, i, e.get("arma", ""), ", ".join(WEAPON_ORDER)])
			continue
		var qty := clampi(_to_int(e.get("cantidad", 1), 1), 1, MAX_UNITS) if expand else 1
		for k in qty:
			counts[cls] = counts.get(cls, 0) + 1
			var base: String = CLS[cls]["base"]
			var nm := str(e.get("nombre", ""))
			if nm == "":
				nm = base if counts[cls] == 1 else "%s %d" % [base, counts[cls]]
			out.append({"nombre": nm, "cls": cls, "weapon": weapon})
	return out


# ---------- Menú principal ----------

const TITLE_ITEMS := [
	["CAMPAÑA", "campana"],
	["MISIONES SUELTAS", "libre"],
	["ESCARAMUZA LIBRE", "escaramuza"],
	["OPCIONES", "opciones"],
	["SALIR DEL JUEGO", "salir"],
]


func _build_title_screen() -> void:
	title_layer = CanvasLayer.new()
	title_layer.layer = 10
	title_layer.visible = false
	add_child(title_layer)
	var bg := TextureRect.new()
	if ResourceLoader.exists("res://assets/ui/menu_fondo.jpg"):
		bg.texture = load("res://assets/ui/menu_fondo.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_layer.add_child(bg)
	# Degradado oscuro de izquierda a derecha: los botones se leen sobre la parte oscura.
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.03, 0.05, 0.94))
	grad.set_color(1, Color(0.02, 0.03, 0.05, 0.10))
	grad.add_point(0.45, Color(0.02, 0.03, 0.05, 0.70))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var shade := TextureRect.new()
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_layer.add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 90)
	margin.add_theme_constant_override("margin_top", 48)
	margin.add_theme_constant_override("margin_bottom", 24)
	title_layer.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)
	var t1 := _plabel("TACTICS", 76)
	t1.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	t1.add_theme_constant_override("outline_size", 6)
	col.add_child(t1)
	var t2 := _plabel("PROTOTYPE 3D", 26, Color(0.85, 0.55, 0.30))
	col.add_child(t2)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 22)
	col.add_child(gap)
	var first: Button = null
	for item in TITLE_ITEMS:
		var b := _pbtn(item[0], _on_title_pick.bind(item[1]), 420)
		b.custom_minimum_size = Vector2(420, 58)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.add_theme_font_size_override("font_size", 24)
		for st in ["normal", "hover", "pressed", "disabled"]:  # aire a la izquierda del texto
			(b.get_theme_stylebox(st) as StyleBoxFlat).content_margin_left = 24
		b.mouse_entered.connect(_title_hover.bind(item[1]))
		b.focus_entered.connect(_title_hover.bind(item[1]))
		if item[1] == "salir":
			var sp := Control.new()
			sp.custom_minimum_size = Vector2(0, 14)
			col.add_child(sp)
		col.add_child(b)
		if item[1] == "campana":
			title_camp_btn = b
		if first == null:
			first = b
	title_desc = _plabel("", 16, Color(0.78, 0.80, 0.86))
	title_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_desc.custom_minimum_size = Vector2(420, 52)
	title_desc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(title_desc)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(fill)
	col.add_child(_plabel("F11: pantalla completa", 13, Color(0.6, 0.62, 0.68)))
	title_layer.set_meta("first", first)


func _show_title() -> void:
	mission_layer.visible = false
	menu_layer.visible = false
	brief_layer.visible = false
	title_layer.visible = true
	title_camp_btn.disabled = _usable_campaigns().is_empty()
	_title_hover("campana" if not title_camp_btn.disabled else "libre")
	(title_layer.get_meta("first") as Button).grab_focus.call_deferred()


func _title_hover(key: String) -> void:
	match key:
		"campana":
			var usable := _usable_campaigns()
			if usable.is_empty():
				title_desc.text = "No hay campañas disponibles."
			else:
				var c: Dictionary = usable[clampi(campaign_idx, 0, usable.size() - 1)]
				var total := (c["ids"] as Array).size()
				var done := mini(_progress_ids(str(c["id"])).size(), total)
				title_desc.text = "%s: %d misiones encadenadas que se desbloquean al vencer. Progreso: %d de %d." % [
					c["nombre"], total, done, total]
		"libre":
			title_desc.text = "Cualquier misión, sin orden ni desbloqueo, incluidas las tuyas en JSON."
		"escaramuza":
			title_desc.text = "Combate rápido: eliges la escuadra, la dificultad y el campo se arma al azar."
		"opciones":
			title_desc.text = "Pantalla, gráficos, audio y juego."
		"salir":
			title_desc.text = "Cerrar el juego."


func _on_title_pick(key: String) -> void:
	match key:
		"campana", "libre":
			_show_missions(key)
		"escaramuza":
			_show_squad_menu({})
		"opciones":
			options.open(func() -> void: (title_layer.get_meta("first") as Button).grab_focus())
		"salir":
			get_tree().quit()


func _build_mission_screen() -> void:
	mission_layer = CanvasLayer.new()
	mission_layer.layer = 10
	mission_layer.visible = false
	add_child(mission_layer)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.9)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	mission_layer.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	mission_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)
	var outer := VBoxContainer.new()
	outer.custom_minimum_size = Vector2(1100, 0)
	outer.add_theme_constant_override("separation", 12)
	panel.add_child(outer)
	mission_screen_title = _plabel("CAMPAÑA", 36)
	outer.add_child(mission_screen_title)
	# Modo: campaña (misiones encadenadas, con desbloqueo) o misiones sueltas
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	outer.add_child(head)
	camp_select = OptionButton.new()
	camp_select.add_theme_font_size_override("font_size", 16)
	camp_select.item_selected.connect(func(i: int) -> void:
		campaign_idx = i
		selected_mission = -1
		_refresh_mission_list())
	head.add_child(camp_select)
	camp_label = _plabel("", 15, Color(0.70, 0.80, 0.92))
	camp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	camp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(camp_label)
	camp_reset_btn = _pbtn("Reiniciar progreso", _on_reset_progress, 190)
	head.add_child(camp_reset_btn)
	head.add_child(_pbtn("Volver", _show_title, 140))
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 20)
	outer.add_child(split)
	# Lista de misiones
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(400, 0)
	left.add_theme_constant_override("separation", 8)
	split.add_child(left)
	mission_list = ItemList.new()
	mission_list.custom_minimum_size = Vector2(400, 350)
	mission_list.add_theme_font_size_override("font_size", 15)
	mission_list.item_selected.connect(_on_mission_selected)
	mission_list.item_activated.connect(func(_i: int) -> void: _on_start_mission_pressed())
	left.add_child(mission_list)
	mission_folder_btn = _pbtn("Abrir las carpetas de misiones", func() -> void: OS.shell_show_in_file_manager(ProjectSettings.globalize_path("user://missions")))
	left.add_child(mission_folder_btn)
	# Detalle
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(660, 0)
	right.add_theme_constant_override("separation", 8)
	split.add_child(right)
	mission_title = _plabel("", 28)
	right.add_child(mission_title)
	mission_meta = _plabel("", 14, Color(0.62, 0.72, 0.85))
	right.add_child(mission_meta)
	mission_detail = RichTextLabel.new()
	mission_detail.bbcode_enabled = true
	mission_detail.custom_minimum_size = Vector2(660, 280)
	mission_detail.scroll_active = true
	right.add_child(mission_detail)
	mission_json = TextEdit.new()
	mission_json.editable = false
	mission_json.custom_minimum_size = Vector2(660, 280)
	mission_json.add_theme_font_size_override("font_size", 13)
	mission_json.visible = false
	right.add_child(mission_json)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	mission_json_btn = _pbtn("Ver JSON", _toggle_json, 150)
	row.add_child(mission_json_btn)
	mission_start_btn = _pbtn("VER BRIEFING", _on_start_mission_pressed)
	mission_start_btn.add_theme_font_size_override("font_size", 22)
	mission_start_btn.custom_minimum_size = Vector2(300, 52)
	mission_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(mission_start_btn)
	right.add_child(row)


## Pantalla de campaña o de misiones sueltas. Sin `mode`, vuelve a la que estaba (p. ej. desde el briefing).
func _show_missions(mode: String = "") -> void:
	if mode != "" and mode != mission_mode:
		mission_mode = mode
		selected_mission = -1
	if mission_mode == "campana" and _usable_campaigns().is_empty():
		mission_mode = "libre"  # no hay ninguna campaña válida
	title_layer.visible = false
	menu_layer.visible = false
	brief_layer.visible = false
	mission_layer.visible = true
	mission_screen_title.text = "CAMPAÑA" if mission_mode == "campana" else "MISIONES SUELTAS"
	mission_folder_btn.visible = mission_mode == "libre"
	_refresh_mission_list()


## Campañas que se pueden jugar (válidas y con al menos una misión).
func _usable_campaigns() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in campaigns:
		if c.get("valida", false) and not (c["ids"] as Array).is_empty():
			out.append(c)
	return out


func _find_mission_index(mid: String) -> int:
	for i in missions.size():
		if str(missions[i].get("id", "")) == mid:
			return i
	return -1


func _refresh_mission_list() -> void:
	mission_list.clear()
	list_rows.clear()
	var campaign_mode := mission_mode == "campana"
	var usable := _usable_campaigns()
	camp_select.visible = campaign_mode and usable.size() > 1
	camp_reset_btn.visible = campaign_mode
	if campaign_mode:
		campaign_idx = clampi(campaign_idx, 0, usable.size() - 1)
		if camp_select.item_count != usable.size():
			camp_select.clear()
			for c in usable:
				camp_select.add_item(str(c["nombre"]))
		camp_select.selected = campaign_idx
		var c: Dictionary = usable[campaign_idx]
		var ids: Array = c["ids"]
		var done := _progress_ids(str(c["id"]))
		var n_done := 0
		var first_open := -1
		for i in ids.size():
			var mi := _find_mission_index(str(ids[i]))
			var m: Dictionary = missions[mi]
			var completed := done.has(ids[i])
			var unlocked := i == 0 or done.has(ids[i - 1])
			list_rows.append({"mi": mi, "locked": not unlocked, "done": completed})
			var txt := "%d. %s" % [i + 1, m["nombre"]]  # el escenario y el tamaño se ven en el detalle
			if completed:
				txt += "  ·  completada"
				n_done += 1
			elif not unlocked:
				txt += "  ·  bloqueada"
			elif first_open < 0:
				first_open = i
			mission_list.add_item(txt)
			if completed:
				mission_list.set_item_custom_fg_color(i, Color(0.55, 0.90, 0.60))
			elif not unlocked:
				mission_list.set_item_custom_fg_color(i, Color(0.50, 0.50, 0.55))
		camp_label.text = "%s — %d de %d misiones completadas" % [c["nombre"], n_done, ids.size()]
		if selected_mission < 0 or selected_mission >= list_rows.size():
			selected_mission = first_open if first_open >= 0 else 0
	else:
		for i in missions.size():
			var m2: Dictionary = missions[i]
			list_rows.append({"mi": i, "locked": false, "done": false})
			var txt2: String
			if m2.get("valida", false):
				txt2 = "%d. %s   (%s %d×%d)" % [i + 1, m2["nombre"], m2["escenario"], m2["w"], m2["h"]]
			else:
				txt2 = "[!] %s  (inválida)" % m2["file"]
			mission_list.add_item(txt2)
			if not m2.get("valida", false):
				mission_list.set_item_custom_fg_color(i, Color(1.0, 0.55, 0.50))
		camp_label.text = "Elige cualquier misión; las sueltas no cuentan para el progreso de la campaña."
		if selected_mission < 0 or selected_mission >= list_rows.size():
			selected_mission = 0
	if list_rows.is_empty():
		mission_title.text = "Sin misiones"
		mission_meta.text = ""
		mission_detail.text = "No se encontró ningún archivo .json de misiones en res://missions ni en user://missions."
		mission_start_btn.disabled = true
		return
	mission_list.select(selected_mission)
	_on_mission_selected(selected_mission)


func _on_mission_selected(row: int) -> void:
	selected_mission = row
	var info: Dictionary = list_rows[row]
	var m: Dictionary = missions[int(info["mi"])]
	var valid: bool = m.get("valida", false)
	mission_title.text = str(m["nombre"])
	var status := ""
	if info["done"]:
		status = "  ·  COMPLETADA"
	elif info["locked"]:
		status = "  ·  BLOQUEADA"
	if valid:
		var dn: String = DIFFICULTY[int(m["dificultad"])]["name"]
		mission_meta.text = "%s  ·  tablero %d×%d  ·  dificultad %s  ·  %s%s" % [m["escenario"], m["w"], m["h"], dn, m["file"], status]
	else:
		mission_meta.text = "%s  ·  misión %s" % [m["file"], m["origen"]]
	var detail := _mission_details_bbcode(m)
	if info["locked"]:
		detail = "[color=#ffcc66][b]Bloqueada:[/b] completa antes la misión anterior de la campaña.[/color]\n\n" + detail
	mission_detail.text = detail
	var original := str(m.get("texto", ""))
	mission_json.text = original if original != "" else JSON.stringify(m.get("raw", {}), "  ", false)
	mission_start_btn.disabled = not valid or info["locked"]


# ---------- Campañas (archivos JSON) ----------
# Una campaña es un .json en res://campaigns o user://campaigns:
# { "id": "<guid>", "nombre": "...", "descripcion": "...", "misiones": ["<id misión 1>", "<id misión 2>", ...] }
# Se juegan en orden: ganar una misión desbloquea la siguiente. El progreso se guarda en campaign.cfg.

func _load_campaigns() -> void:
	campaigns.clear()
	DirAccess.make_dir_recursive_absolute("user://campaigns")
	for dir_path in CAMPAIGN_DIRS:
		var origin := "incluida" if dir_path.begins_with("res://") else "personalizada"
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		var files: Array = []
		for f in d.get_files():
			if f.ends_with(".json"):
				files.append(f)
		files.sort()
		for f in files:
			var path := dir_path.path_join(f)
			var data: Variant = _read_json_file(path)
			var text := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
			var c: Dictionary
			if typeof(data) != TYPE_DICTIONARY:
				c = {"file": f, "nombre": f, "descripcion": "", "ids": [], "valida": false, "origen": origin,
					"errores": ["el archivo no es un JSON válido (se esperaba un objeto { ... })"]}
			else:
				c = _normalize_campaign(data, f, origin)
			c["texto"] = text
			campaigns.append(c)


func _normalize_campaign(raw: Dictionary, file: String, origin: String) -> Dictionary:
	var errs: Array[String] = []
	var c := {"file": file, "origen": origin, "raw": raw}
	c["id"] = str(raw.get("id", ""))
	if c["id"] == "":
		errs.append("falta 'id' (un GUID único)")
	c["nombre"] = str(raw.get("nombre", ""))
	if c["nombre"] == "":
		errs.append("falta 'nombre'")
		c["nombre"] = file
	c["descripcion"] = str(raw.get("descripcion", ""))
	var ids: Array = []
	var list: Variant = raw.get("misiones", [])
	if typeof(list) != TYPE_ARRAY or (list as Array).is_empty():
		errs.append("'misiones' debe ser una lista con los id de las misiones, en orden")
	else:
		for i in (list as Array).size():
			var mid := str(list[i])
			var mi := _find_mission_index(mid)
			if mi < 0:
				errs.append("misiones[%d]: no existe ninguna misión con id '%s'" % [i, mid])
			elif not missions[mi].get("valida", false):
				errs.append("misiones[%d]: la misión '%s' tiene errores" % [i, missions[mi]["nombre"]])
			elif ids.has(mid):
				errs.append("misiones[%d]: la misión '%s' está repetida" % [i, missions[mi]["nombre"]])
			else:
				ids.append(mid)
	c["ids"] = ids
	c["errores"] = errs
	c["valida"] = errs.is_empty()
	return c


## Id de las misiones completadas de una campaña.
func _progress_ids(cid: String) -> Array:
	var cfg := ConfigFile.new()
	if cfg.load(campaign_save_path) == OK:
		var v: Variant = cfg.get_value("progreso", cid, [])
		if typeof(v) == TYPE_ARRAY:
			return v
	return []


func _progress_set(cid: String, ids: Array) -> void:
	var cfg := ConfigFile.new()
	cfg.load(campaign_save_path)  # si no existe todavía, se crea
	cfg.set_value("progreso", cid, ids)
	cfg.save(campaign_save_path)


func _current_campaign() -> Dictionary:
	for c in campaigns:
		if str(c.get("id", "")) == campaign_ctx and c.get("valida", false):
			return c
	return {}


## Marca la misión actual como completada en la campaña en curso (si la hay).
func _campaign_mark_done() -> void:
	var c := _current_campaign()
	var mid := str(current_mission.get("id", ""))
	if c.is_empty() or not (c["ids"] as Array).has(mid):
		return
	var done := _progress_ids(campaign_ctx)
	if not done.has(mid):
		done.append(mid)
		_progress_set(campaign_ctx, done)
		_log("Misión completada: progreso de la campaña guardado.", 2)


## Id de la misión que sigue en la campaña en curso, o "" si era la última.
func _campaign_next_id() -> String:
	var c := _current_campaign()
	if c.is_empty():
		return ""
	var ids: Array = c["ids"]
	var i := ids.find(str(current_mission.get("id", "")))
	if i < 0 or i + 1 >= ids.size():
		return ""
	return str(ids[i + 1])


func _on_reset_progress() -> void:
	var usable := _usable_campaigns()
	if usable.is_empty():
		return
	if not camp_reset_armed:
		camp_reset_armed = true
		camp_reset_btn.text = "¿Seguro? Pulsa otra vez"
		get_tree().create_timer(3.0, true).timeout.connect(func() -> void:
			camp_reset_armed = false
			camp_reset_btn.text = "Reiniciar progreso")
		return
	camp_reset_armed = false
	camp_reset_btn.text = "Reiniciar progreso"
	_progress_set(str(usable[campaign_idx]["id"]), [])
	selected_mission = -1
	_refresh_mission_list()


func _mission_details_bbcode(m: Dictionary) -> String:
	var out := ""
	if not m.get("valida", false):
		out += "[color=#ff8a80][b]Esta misión tiene errores y no se puede jugar:[/b][/color]\n"
		for e in m.get("errores", []):
			out += "  • %s\n" % e
		return out
	out += str(m["historia"]) + "\n\n"
	out += "[b]Objetivo:[/b] %s\n\n" % m["objetivo"]
	var squad: Array = m["cuadrilla"]
	if squad.is_empty():
		out += "[b]Tu cuadrilla:[/b] eliges a tus %d soldados antes de empezar.\n" % int(m["tam"])
	else:
		out += "[b]Tu cuadrilla (%d):[/b]\n" % squad.size()
		for e in squad:
			out += "  • %s — %s · %s\n" % [e["nombre"], e["cls"], e["weapon"]]
	var counts := {}
	for e in m["enemigos"]:
		counts[e["cls"]] = counts.get(e["cls"], 0) + 1
	out += "\n[b]Enemigos (%d):[/b] " % (m["enemigos"] as Array).size()
	var parts: Array = []
	for k in counts:
		parts.append("%s ×%d" % [k, counts[k]])
	out += ", ".join(parts) + "\n"
	if m.get("clasico", false):
		out += "\n[b]Obstáculos:[/b] mapa clásico\n"
	else:
		out += "\n[b]Obstáculos:[/b] %d altos y %d bajos\n" % [m["altos"], m["bajos"]]
	return out


func _toggle_json() -> void:
	var show_json := not mission_json.visible
	mission_json.visible = show_json
	mission_detail.visible = not show_json
	mission_json_btn.text = "Ver detalles" if show_json else "Ver JSON"


## Botón principal de la pantalla de misiones: abre el briefing de la misión elegida.
func _on_start_mission_pressed() -> void:
	if selected_mission < 0 or selected_mission >= list_rows.size():
		return
	var info: Dictionary = list_rows[selected_mission]
	var m: Dictionary = missions[int(info["mi"])]
	if not m.get("valida", false) or info["locked"]:
		return
	campaign_ctx = ""
	if mission_mode == "campana":
		campaign_ctx = str(_usable_campaigns()[campaign_idx]["id"])
	_open_briefing(m)


# ---------- Briefing de la misión ----------

func _build_briefing() -> void:
	brief_layer = CanvasLayer.new()
	brief_layer.layer = 12
	brief_layer.visible = false
	add_child(brief_layer)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.93)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	brief_layer.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	brief_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(1060, 0)
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	vb.add_child(_plabel("BRIEFING DE MISIÓN", 15, Color(0.60, 0.70, 0.85)))
	brief_title = _plabel("", 42)
	vb.add_child(brief_title)
	brief_meta = _plabel("", 15, Color(0.62, 0.72, 0.85))
	vb.add_child(brief_meta)
	vb.add_child(HSeparator.new())
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	vb.add_child(cols)
	brief_story = RichTextLabel.new()
	brief_story.bbcode_enabled = true
	brief_story.custom_minimum_size = Vector2(640, 330)
	brief_story.add_theme_font_size_override("normal_font_size", 17)
	brief_story.add_theme_font_size_override("bold_font_size", 17)
	brief_story.scroll_active = true
	cols.add_child(brief_story)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(360, 0)
	right.add_theme_constant_override("separation", 6)
	cols.add_child(right)
	right.add_child(_plabel("Despliegue", 17))
	brief_map = Control.new()
	brief_map.custom_minimum_size = Vector2(360, 310)
	brief_map.draw.connect(_draw_brief_map)
	right.add_child(brief_map)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.add_child(_pbtn("Atrás", _briefing_back, 140))
	var go := _pbtn("COMENZAR MISIÓN", _briefing_start)
	go.add_theme_font_size_override("font_size", 22)
	go.custom_minimum_size = Vector2(300, 54)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(go)
	vb.add_child(row)


func _open_briefing(m: Dictionary) -> void:
	title_layer.visible = false
	brief_mission = m
	brief_title.text = str(m["nombre"])
	var dn: String = DIFFICULTY[int(m["dificultad"])]["name"]
	var meta := "%s  ·  tablero %d×%d  ·  dificultad %s" % [m["escenario"], m["w"], m["h"], dn]
	var c := _current_campaign()
	if not c.is_empty():
		meta += "  ·  campaña: %s" % c["nombre"]
	brief_meta.text = meta
	brief_story.text = _mission_details_bbcode(m)
	mission_layer.visible = false
	menu_layer.visible = false
	brief_layer.visible = true
	brief_map.queue_redraw()


func _briefing_back() -> void:
	brief_layer.visible = false
	_show_missions()


func _briefing_start() -> void:
	brief_layer.visible = false
	var m := brief_mission
	if (m["cuadrilla"] as Array).is_empty():
		_show_squad_menu(m)  # la misión deja elegir la escuadra
	else:
		current_mission = m.duplicate(true)
		_start_mission(false)


## Esquema del despliegue: forma del tablero, zonas de cada bando y una idea de los obstáculos.
func _draw_brief_map() -> void:
	if brief_mission.is_empty():
		return
	var w := int(brief_mission["w"])
	var h := int(brief_mission["h"])
	var area := brief_map.size
	var sc := minf((area.x - 24.0) / w, (area.y - 44.0) / h)
	var bs := Vector2(w, h) * sc
	var org := Vector2((area.x - bs.x) / 2.0, 6.0 + (area.y - 44.0 - bs.y) / 2.0)
	var font := brief_map.get_theme_default_font()
	brief_map.draw_rect(Rect2(org, bs), Color(0.17, 0.15, 0.13))
	var horizontal := w >= h
	var depth := 0.16
	var pz: Rect2
	var ez: Rect2
	if horizontal:
		pz = Rect2(org, Vector2(bs.x * depth, bs.y))
		ez = Rect2(org + Vector2(bs.x * (1.0 - depth), 0.0), Vector2(bs.x * depth, bs.y))
	else:
		pz = Rect2(org + Vector2(0.0, bs.y * (1.0 - depth)), Vector2(bs.x, bs.y * depth))
		ez = Rect2(org, Vector2(bs.x, bs.y * depth))
	brief_map.draw_rect(pz, Color(0.25, 0.55, 1.0, 0.45))
	brief_map.draw_rect(ez, Color(1.0, 0.30, 0.30, 0.45))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(brief_mission.get("id", "")))
	var tall := int(brief_mission.get("altos", 0))
	var low := int(brief_mission.get("bajos", 0))
	for i in mini(tall + low, 170):
		var u := rng.randf_range(depth + 0.03, 1.0 - depth - 0.03)
		var v := rng.randf()
		var pos := org + (Vector2(u * bs.x, v * bs.y) if horizontal else Vector2(v * bs.x, u * bs.y))
		var big := i < tall
		var s := maxf(2.0, sc * (1.0 if big else 0.7))
		brief_map.draw_rect(Rect2(pos, Vector2(s, s)), Color(0.66, 0.66, 0.72) if big else Color(0.58, 0.44, 0.30))
	brief_map.draw_rect(Rect2(org, bs), Color(0.50, 0.62, 0.80, 0.95), false, 2.0)
	var ly := area.y - 24.0
	brief_map.draw_rect(Rect2(8.0, ly, 12.0, 12.0), Color(0.25, 0.55, 1.0, 0.8))
	brief_map.draw_string(font, Vector2(26.0, ly + 11.0), "Tu despliegue", HORIZONTAL_ALIGNMENT_LEFT, 110, 13, Color(0.9, 0.9, 0.95))
	brief_map.draw_rect(Rect2(140.0, ly, 12.0, 12.0), Color(1.0, 0.30, 0.30, 0.8))
	brief_map.draw_string(font, Vector2(158.0, ly + 11.0), "Enemigos", HORIZONTAL_ALIGNMENT_LEFT, 90, 13, Color(0.9, 0.9, 0.95))
	brief_map.draw_string(font, Vector2(area.x - 110.0, ly + 11.0), "%d × %d casillas" % [w, h], HORIZONTAL_ALIGNMENT_RIGHT, 104, 13, Color(0.7, 0.8, 0.9))


## Tras ganar una misión de campaña: recarga la escena y abre el briefing de la siguiente
## (así el estado de la misión anterior no queda a medias).
func _next_mission() -> void:
	if next_mission_id == "":
		return
	_persist["pending"] = "briefing"
	_persist["brief_mission"] = next_mission_id
	_reload_game()


## Escaramuza libre: tablero clásico de 14×9 con la escuadra y las opciones del menú.
func _skirmish_mission() -> Dictionary:
	var diff: Dictionary = DIFFICULTY[difficulty_choice]
	var squad: Array = []
	var counts := {}
	for i in SQUAD_SIZE:
		var cn: String = CLASS_ORDER[squad_choice[i]]
		counts[cn] = counts.get(cn, 0) + 1
		var base: String = CLS[cn]["base"]
		squad.append({"nombre": base if counts[cn] == 1 else "%s %d" % [base, counts[cn]], "cls": cn, "weapon": WEAPON_ORDER[weapon_choice[i]]})
	var roster: Array = []
	if stage.has("enemies"):
		roster = (stage["enemies"] as Array).duplicate(true)
	else:
		roster = _random_enemy_roster(diff["count"])
	var dc: Array = DENSITY_COUNTS[density_choice]
	return {"id": "escaramuza", "nombre": "Escaramuza libre", "escenario": "Desierto", "historia": "",
		"objetivo": "Elimina a todos los enemigos.", "w": 14, "h": 9, "dificultad": difficulty_choice,
		"altos": dc[0], "bajos": dc[1], "clasico": density_choice == 0, "cuadrilla": squad, "enemigos": roster,
		"tam": SQUAD_SIZE, "origen": "Escaramuza", "valida": true}


func _show_menu() -> void:
	audio.music("menu")
	audio.ambient("")
	for u in units:
		u.node.queue_free()
	units.clear()
	if corpse_root != null:
		for c in corpse_root.get_children():
			c.queue_free()
	selected = null
	skill_mode = false
	action_mode = ""
	_close_wheel()
	end_layer.visible = false
	brief_layer.visible = false
	in_menu = true
	hud_layer.visible = false
	if markers != null:
		for c in markers.get_children():
			c.queue_free()
	_update_laser()
	_show_title()


func _start_mission(replay: bool = false) -> void:
	_reset_stats()
	title_layer.visible = false
	end_layer.visible = false
	mission_layer.visible = false
	menu_layer.visible = false
	brief_layer.visible = false
	if current_mission.is_empty() or (current_mission.get("origen", "") == "Escaramuza" and not replay):
		current_mission = _skirmish_mission()
	var m: Dictionary = current_mission
	_persist["squad"] = squad_choice.duplicate()
	_persist["weapons"] = weapon_choice.duplicate()
	_persist["density"] = density_choice
	_persist["difficulty"] = difficulty_choice
	_persist["stage"] = stage
	_persist["mission"] = m
	_persist["campaign"] = campaign_ctx
	W = int(m["w"])
	H = int(m["h"])
	audio.music("combate")
	audio.ambient(m["escenario"])
	mission_diff = int(m["dificultad"])
	var diff: Dictionary = DIFFICULTY[mission_diff]
	ai_level = diff["ai"]
	var saved: Dictionary = _persist.get("last", {}) if replay else {}
	var squad: Array = m["cuadrilla"]
	var roster: Array = []
	if not saved.is_empty():
		roster = (saved["roster"] as Array).duplicate(true)  # mismos enemigos
	else:
		roster = (m["enemigos"] as Array).duplicate(true)
	_apply_scenario(m["escenario"])
	_compute_spawns(squad.size(), roster.size())
	units.clear()
	_build_board()
	if not saved.is_empty():
		cover = (saved["cover"] as Dictionary).duplicate()  # mismo mapa
	else:
		_generate_cover_for(m)
	_rebuild_cover_meshes()
	for i in squad.size():
		var e: Dictionary = squad[i]
		units.append(_make_unit(e["cls"], e["weapon"], player_spawns[i], e["nombre"]))
	for i in roster.size():
		var r: Dictionary = roster[i]
		units.append(_make_unit(r["cls"], r["weapon"], enemy_spawns[i], "%s %s" % [r["cls"], char(65 + i)], 1, diff["hp"]))
	last_mission = {"cover": cover.duplicate(), "roster": roster.duplicate(true)}
	_persist["last"] = last_mission
	for u in units:
		_spawn_node(u)
	selected = null
	skill_mode = false
	action_mode = ""
	player_turn = true
	busy = false
	game_over = false
	in_menu = false
	if str(m.get("origen", "")) == "Escaramuza":
		message = "Tu turno. Selecciona una unidad."
		if stage.has("intro"):
			message = "%s  %s" % [stage["intro"], message]
	else:
		message = "%s — %s" % [m["nombre"], m["objetivo"]]
	hud_layer.visible = true
	# Cámara: tablero pequeño completo; tablero grande, sobre tu escuadra
	cam_max = clampf(maxf(W, H) * 0.9, 30.0, 60.0)
	pivot.rotation_degrees.y = 0.0
	if W * H <= 400:
		pivot.position = Vector3.ZERO
		cam_dist = 16.0
	else:
		var cen := Vector3.ZERO
		var n_allies := 0
		for u in units:
			if u.team == 0:
				cen += u.node.position
				n_allies += 1
		cen /= maxf(1.0, float(n_allies))
		pivot.position = Vector3(cen.x, 0.0, cen.z)
		cam_dist = clampf(minf(W, H) * 0.7, 14.0, 24.0)
	cam_pitch = 49.0
	_snap_camera()
	_update_camera()
	mission_info = {"allies": squad.size(), "enemies": roster.size()}
	_log("Misión: %s (%d×%d, %s). %d soldados contra %d enemigos, dificultad %s." % [
		m["nombre"], W, H, m["escenario"], squad.size(), roster.size(), diff["name"]], 2)
	_log("— Turno 1 —", 2)
	refresh()
	get_tree().create_timer(0.5, false).timeout.connect(func() -> void:
		if player_turn and not game_over and not in_menu:
			_show_turn_banner(true))


## Aviso de turno: una franja que cruza el centro de la pantalla con "TU TURNO" o "TURNO DEL
## RIVAL". Entra barriendo, se queda un momento y se desvanece; no bloquea el mouse. Se construye
## una vez y se reutiliza. Con await, termina cuando el aviso ya se leyó.
const BANNER_IN := 0.4
const BANNER_HOLD := 1.4
const BANNER_OUT := 0.5
var _banner_tween: Tween
var _banner_parts := {}


func _build_turn_banner() -> void:
	turn_banner = CanvasLayer.new()
	turn_banner.layer = 15
	turn_banner.visible = false
	add_child(turn_banner)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	turn_banner.add_child(root)
	# Franja: oscura al centro y transparente hacia los lados, con dos filetes del color del bando.
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.03, 0.05, 0.0))
	grad.set_color(1, Color(0.02, 0.03, 0.05, 0.0))
	grad.add_point(0.5, Color(0.02, 0.03, 0.05, 0.82))
	grad.add_point(0.25, Color(0.02, 0.03, 0.05, 0.6))
	grad.add_point(0.75, Color(0.02, 0.03, 0.05, 0.6))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_to = Vector2(1, 0)
	var band := TextureRect.new()
	band.texture = gt
	band.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	band.stretch_mode = TextureRect.STRETCH_SCALE
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.anchor_right = 1.0
	band.anchor_top = 0.5
	band.anchor_bottom = 0.5
	band.offset_top = -62
	band.offset_bottom = 62
	band.pivot_offset = Vector2(0, 62)
	root.add_child(band)
	var lines: Array[ColorRect] = []
	for y in [0, 122]:  # filetes arriba y abajo de la franja
		var line := ColorRect.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.anchor_left = 0.2
		line.anchor_right = 0.8
		line.offset_top = y
		line.offset_bottom = y + 2
		band.add_child(line)
		lines.append(line)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", -4)
	band.add_child(box)
	var small := _plabel("", 18, Color(0.85, 0.87, 0.92))
	small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(small)
	var big := _plabel("", 56)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	big.add_theme_constant_override("outline_size", 8)
	box.add_child(big)
	_banner_parts = {"root": root, "band": band, "lines": lines, "box": box, "small": small, "big": big}


func _show_turn_banner(player: bool) -> void:
	if turn_banner == null:
		_build_turn_banner()
	var p := _banner_parts
	var col := Color(0.45, 0.78, 1.0) if player else Color(1.0, 0.36, 0.30)
	(p["small"] as Label).text = "TURNO %d" % turn_number
	(p["big"] as Label).text = "TU TURNO" if player else "TURNO DEL RIVAL"
	(p["big"] as Label).add_theme_color_override("font_color", col)
	for line: ColorRect in p["lines"]:
		line.color = Color(col.r, col.g, col.b, 0.85)
	var root: Control = p["root"]
	var band: Control = p["band"]
	var box: Control = p["box"]
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	root.modulate.a = 1.0
	band.scale = Vector2(1, 0.0)
	box.modulate.a = 0.0
	box.position.x = -80.0 if player else 80.0
	turn_banner.visible = true
	# Animación: la franja se abre, el texto entra deslizándose, pausa y se desvanece.
	var tw := create_tween()
	_banner_tween = tw
	tw.set_ignore_time_scale(true)  # misma duración con cualquier velocidad de animación
	tw.tween_property(band, "scale", Vector2.ONE, BANNER_IN * 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(box, "modulate:a", 1.0, BANNER_IN).set_delay(0.1)
	tw.parallel().tween_property(box, "position:x", 0.0, BANNER_IN).set_delay(0.1) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_interval(BANNER_HOLD)
	tw.tween_property(root, "modulate:a", 0.0, BANNER_OUT)
	tw.tween_callback(func() -> void: turn_banner.visible = false)
	# Quien espera sigue cuando el aviso ya se leyó (sin esperar el desvanecido).
	await get_tree().create_timer(BANNER_IN + BANNER_HOLD, false, false, true).timeout


func _build_camera() -> void:
	pivot = Node3D.new()
	add_child(pivot)
	cam = Camera3D.new()
	cam.fov = 45
	pivot.add_child(cam)
	_update_camera()


func _update_camera() -> void:
	var pr := deg_to_rad(cam_pitch)
	cam.position = Vector3(0, sin(pr), cos(pr)) * cam_dist
	cam.look_at(pivot.global_position)
	if sun_light != null:  # las sombras deben cubrir lo que la cámara ve al alejarse
		sun_light.directional_shadow_max_distance = clampf(cam_dist * 2.4, 34.0, 130.0)


func _process(delta: float) -> void:
	_camera_input(delta / maxf(Engine.time_scale, 0.01))
	if sel_ring != null and is_instance_valid(sel_ring) and sel_ring.visible and selected != null and selected.node != null:
		ring_t += delta
		var pulse := 1.0 + 0.05 * sin(ring_t * 3.2)
		sel_ring.position = selected.node.position + Vector3(0, 0.05, 0)
		sel_ring.scale = Vector3(pulse, 0.18, pulse)


## Teclado (Q/E, flechas, WASD) y bordes de la pantalla mueven el destino de la cámara; luego la
## cámara se acerca a ese destino con suavidad (el tiempo es real: no depende de la velocidad del juego).
func _camera_input(dt: float) -> void:
	if pivot == null or cam == null:
		return
	var playing := not in_menu and not pause_open and not options.visible
	if playing:
		var yaw := 0.0
		if Input.is_key_pressed(KEY_Q):
			yaw += 1.0
		if Input.is_key_pressed(KEY_E):
			yaw -= 1.0
		cam_yaw_t += yaw * 90.0 * settings.cam_speed * dt
		var dir := Vector3(Input.get_axis("ui_left", "ui_right"), 0, Input.get_axis("ui_up", "ui_down"))
		dir.x += float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))
		dir.z += float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
		if settings.edge_scroll and not left_dragging and not mid_drag \
				and DisplayServer.window_is_focused():
			var m := get_viewport().get_mouse_position()
			var vs := get_viewport().get_visible_rect().size
			if Rect2(Vector2.ZERO, vs).has_point(m):
				if m.x < EDGE_SCROLL_PX:
					dir.x -= 1.0
				elif m.x > vs.x - EDGE_SCROLL_PX:
					dir.x += 1.0
				if m.y < EDGE_SCROLL_PX:
					dir.z -= 1.0
				elif m.y > vs.y - EDGE_SCROLL_PX:
					dir.z += 1.0
		if dir != Vector3.ZERO:
			cam_pos_t += _cam_basis() * dir.limit_length(1.0) * 9.0 * maxf(1.0, cam_dist / 16.0) * settings.cam_speed * dt
	cam_pos_t.x = clampf(cam_pos_t.x, -W / 2.0, W / 2.0)
	cam_pos_t.z = clampf(cam_pos_t.z, -H / 2.0, H / 2.0)
	if pivot.position.distance_to(cam_pos_t) < 0.002 and absf(pivot.rotation_degrees.y - cam_yaw_t) < 0.02 \
			and absf(cam_dist - cam_dist_t) < 0.002 and absf(cam_pitch - cam_pitch_t) < 0.02:
		return  # ya llegó: no recalcular la cámara cada cuadro
	var k := 1.0 - exp(-CAM_SMOOTH * dt)
	pivot.position = pivot.position.lerp(cam_pos_t, k)
	pivot.rotation_degrees.y = lerpf(pivot.rotation_degrees.y, cam_yaw_t, k)
	cam_dist = lerpf(cam_dist, cam_dist_t, k)
	cam_pitch = lerpf(cam_pitch, cam_pitch_t, k)
	_update_camera()
	if playing and not left_dragging:
		var t := _mouse_tile()  # el terreno se mueve bajo el mouse: actualiza la casilla apuntada
		if t != hover:
			hover = t
			refresh()


## Orientación horizontal del destino de la cámara (para mover en la dirección en que se mira).
func _cam_basis() -> Basis:
	return Basis(Vector3.UP, deg_to_rad(cam_yaw_t))


## Lleva los destinos a donde está la cámara (al empezar la misión o al colocarla a mano).
func _snap_camera() -> void:
	cam_pos_t = pivot.position
	cam_yaw_t = pivot.rotation_degrees.y
	cam_dist_t = cam_dist
	cam_pitch_t = cam_pitch


## Centra la cámara en el soldado seleccionado (tecla F).
func _focus_selected() -> void:
	if selected != null and selected.node != null:
		cam_pos_t = Vector3(selected.node.position.x, 0.0, selected.node.position.z)


## Cursor según lo que hay bajo el mouse: mover, disparar, habilidad, no permitido o arrastrar.
func _update_cursor() -> void:
	var shape := Input.CURSOR_ARROW
	if left_dragging or mid_drag:
		shape = Input.CURSOR_DRAG
	elif not in_menu and not pause_open and not wheel_open and _can_act() and selected != null \
			and in_bounds(hover):
		var u := unit_at(hover)
		if skill_mode:
			shape = Input.CURSOR_HELP
		elif u != null and u.team == 1:
			var can := selected.ap > 0 and can_shoot(selected, u) and action_mode != "move"
			shape = Input.CURSOR_CROSS if can else Input.CURSOR_FORBIDDEN
		elif u == null and selected.ap > 0 and action_mode != "shoot":
			if reachable(selected).has(hover):
				shape = Input.CURSOR_MOVE
			elif not cover.has(hover):
				shape = Input.CURSOR_FORBIDDEN
	if shape != cursor_shape:
		cursor_shape = shape
		Input.set_default_cursor_shape(shape)


# ---------- Menú y arranque de misión ----------

# ---------- Utilidades de juego ----------

func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < W and p.y < H


func unit_at(p: Vector2i) -> Unit:
	for u in units:
		if u.pos == p:
			return u
	return null


func manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func reachable(u: Unit, max_dist: int = -1) -> Dictionary:
	var limit := u.move_range if max_dist < 0 else max_dist
	var dist := {u.pos: 0}
	var queue: Array[Vector2i] = [u.pos]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if dist[cur] >= limit:
			continue
		for d in DIRS:
			var n: Vector2i = cur + d
			if dist.has(n) or not in_bounds(n) or cover.has(n) or unit_at(n) != null:
				continue
			dist[n] = dist[cur] + 1
			queue.append(n)
	return dist


func find_path(u: Unit, dest: Vector2i) -> Array[Vector2i]:
	var parent := {u.pos: u.pos}
	var queue: Array[Vector2i] = [u.pos]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == dest:
			break
		for d in DIRS:
			var n: Vector2i = cur + d
			if parent.has(n) or not in_bounds(n) or cover.has(n) or unit_at(n) != null:
				continue
			parent[n] = cur
			queue.append(n)
	var path: Array[Vector2i] = []
	if not parent.has(dest):
		return path
	var c: Vector2i = dest
	while c != u.pos:
		path.push_front(c)
		c = parent[c]
	return path


func has_los(a: Vector2i, b: Vector2i) -> bool:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i in range(1, steps):
		var t := float(i) / steps
		var p := Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		if cover.get(p, 0) == 2:
			return false
	return true


func can_shoot(att: Unit, tgt: Unit) -> bool:
	return manhattan(att.pos, tgt.pos) <= att.rng and has_los(att.pos, tgt.pos)


## Nivel de cobertura del objetivo frente al atacante: 0 = expuesto, 1 = media, 2 = total.
## La cobertura solo cuenta si está del lado del atacante (flanquear la ignora).
func cover_level(att: Unit, tgt: Unit) -> int:
	var dx := signi(att.pos.x - tgt.pos.x)
	var dy := signi(att.pos.y - tgt.pos.y)
	var best := 0
	if dx != 0:
		best = maxi(best, cover.get(tgt.pos + Vector2i(dx, 0), 0))
	if dy != 0:
		best = maxi(best, cover.get(tgt.pos + Vector2i(0, dy), 0))
	return best


func hit_chance(att: Unit, tgt: Unit, bonus: int = 0) -> int:
	var chance := att.aim - manhattan(att.pos, tgt.pos) * 3 + bonus
	chance -= COVER_PENALTY[cover_level(att, tgt)]
	return clampi(chance, 5, 95)


func _target_color(att: Unit, tgt: Unit, alpha: float) -> Color:
	var c: Color = COVER_COLORS[cover_level(att, tgt)]
	return Color(c.r, c.g, c.b, alpha)


func _can_act() -> bool:
	return player_turn and not busy and not game_over and not in_menu


# ---------- Acciones (animadas) ----------

func _face(u: Unit, p: Vector2i) -> void:
	var t := _tile_to_world(p)
	t.y = u.node.position.y
	if t.distance_to(u.node.position) > 0.01:
		u.node.look_at(t, Vector3.UP)


func do_move(u: Unit, dest: Vector2i) -> void:
	var path := find_path(u, dest)
	u.ap -= 1
	_log("%s se mueve." % u.uname, u.team)
	# Si llega corriendo a una casilla con cobertura contigua, el último tramo es una barrida.
	var slide := path.size() >= 2 and _cover_dir_at(dest) != Vector2i.ZERO \
			and u.anim != null and u.anim.has_animation("slide")
	_play(u, "run", 0.15)
	var run_dust := _ground_dust(u, 20, 1.0) if GROUND_DUST.has(current_scenario) else null
	for i in path.size():
		var p: Vector2i = path[i]
		var first := i == 0
		var last := i == path.size() - 1
		_turn_to(u, p)
		var tw := create_tween()
		if slide and last:
			if run_dust != null:
				run_dust.emitting = false
			audio.play_at("slide", u.node.position, 0.0)
			_play(u, "slide", 0.06)
			_slide_dust(u)
			tw.tween_property(u.node, "position", _tile_to_world(p), SLIDE_TIME) \
					.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		else:
			# Arranca acelerando y frena al llegar; entre medio, a velocidad constante.
			var step := tw.tween_property(u.node, "position", _tile_to_world(p),
					RUN_STEP_TIME * (1.3 if first or last else 1.0))
			audio.play_at(_step_bank(), u.node.position, -8.0, 1.0, 0.1)
			if first and last:
				step.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			elif first:
				step.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
			elif last:
				step.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		await tw.finished
		u.pos = p
		# Vigilancia: quien esté en guardia dispara al rival que se mueve a su vista
		# (vale para los dos bandos).
		for w in units.filter(func(x: Unit) -> bool: return x.team != u.team and x.watch):
			if units.has(u) and units.has(w) and can_shoot(w, u):
				w.watch = false
				message = "¡%s dispara en vigilancia!" % w.uname
				_log(message, w.team)
				refresh()
				await _shot(w, u, -10, 0)
				_check_end()
		if not units.has(u):
			_stop_dust(run_dust)
			return
	_stop_dust(run_dust)
	_face_cover(u)
	_settle(u, 0.2, true)
	refresh()


## Tono de voz propio de cada soldado (estable durante la partida): más grave el Pesado, más agudo
## el Explorador y una variación según el nombre, para que no todos suenen igual.
func _voice_pitch(u: Unit) -> float:
	var base: float = {"Pesado": 0.9, "Explorador": 1.07, "Francotirador": 1.02}.get(u.cls, 1.0)
	return base * (0.94 + float(absi(hash(u.uname)) % 13) / 100.0)


## Pasos según el suelo: arena y tierra suenan blandos; el concreto, duro.
func _step_bank() -> String:
	return "step_soft" if GROUND_DUST.has(current_scenario) else "step_hard"


## Gira al soldado hacia la casilla `p` con suavidad (sin esperar a que termine).
func _turn_to(u: Unit, p: Vector2i, time: float = TURN_TIME) -> void:
	var d := _tile_to_world(p) - u.node.position
	if Vector2(d.x, d.z).length() < 0.01:
		return
	var yaw := atan2(-d.x, -d.z)  # el frente del modelo es -Z
	var tw := create_tween()
	tw.tween_property(u.node, "rotation:y", u.node.rotation.y + angle_difference(u.node.rotation.y, yaw), time)


## Emisor de polvo en los pies del soldado; las nubes quedan donde se levantan.
## Se detiene con _stop_dust.
func _ground_dust(u: Unit, amount: int, lifetime: float, color: Color = Color(0, 0, 0, 0)) -> CPUParticles3D:
	if color.a == 0.0:
		color = GROUND_DUST.get(current_scenario, Color(0.55, 0.55, 0.55, 0.30))
	var dust := CPUParticles3D.new()
	var dm := SphereMesh.new()
	dm.radius = 0.12
	dm.height = 0.24
	dm.radial_segments = 6
	dm.rings = 3
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(color.r, color.g, color.b, color.a * 0.6)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.material = dmat
	dust.mesh = dm
	dust.amount = amount
	dust.lifetime = lifetime
	dust.local_coords = false
	dust.direction = Vector3.UP
	dust.spread = 70.0
	dust.initial_velocity_min = 0.25
	dust.initial_velocity_max = 0.8
	dust.gravity = Vector3(0, 0.15, 0)
	dust.damping_min = 1.0
	dust.damping_max = 2.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = 0.15
	dust.scale_amount_min = 0.6
	dust.scale_amount_max = 1.8
	var curve := Curve.new()  # crece y se desvanece en tamaño
	curve.add_point(Vector2(0.0, 0.4))
	curve.add_point(Vector2(0.35, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	dust.scale_amount_curve = curve
	dust.position = Vector3(0, 0.06, 0)
	u.node.add_child(dust)
	dust.emitting = true
	return dust


## Deja de emitir y borra el emisor cuando se desvanecen las últimas nubes.
func _stop_dust(dust: CPUParticles3D) -> void:
	if dust == null or not is_instance_valid(dust):
		return
	dust.emitting = false
	get_tree().create_timer(dust.lifetime + 0.2, false).timeout.connect(func() -> void:
		if is_instance_valid(dust):
			dust.queue_free())


## Polvo de la barrida: más denso que el de la carrera (en suelo duro, una nube gris tenue).
func _slide_dust(u: Unit) -> void:
	var dust := _ground_dust(u, 30, 0.9)
	get_tree().create_timer(SLIDE_TIME * 0.8, false).timeout.connect(func() -> void: _stop_dust(dust))


func _float_text(pos: Vector3, text: String, color: Color) -> void:
	var lb := Label3D.new()
	lb.text = text
	lb.modulate = color
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.pixel_size = 0.008
	lb.font_size = 64
	lb.outline_size = 14
	lb.position = pos
	add_child(lb)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(lb, "position:y", pos.y + 1.0, 0.9)
	tw.tween_property(lb, "modulate:a", 0.0, 0.9)
	tw.chain().tween_callback(lb.queue_free)


func _fly(from: Vector3, to: Vector3, radius: float, color: Color, time: float) -> void:
	var proj := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	proj.mesh = sm
	proj.material_override = _glow_mat(color)
	proj.position = from
	add_child(proj)
	var tw := create_tween()
	tw.tween_property(proj, "position", to, time)
	await tw.finished
	proj.queue_free()


## Un disparo. Devuelve 0 = fallo, 1 = impacto, 2 = baja.
func _shot(att: Unit, tgt: Unit, aim_bonus: int, dmg_bonus: int) -> int:
	_face(att, tgt.pos)
	var chance := hit_chance(att, tgt, aim_bonus)
	var dmg := att.dmg + dmg_bonus
	var hit := randi() % 100 < chance
	var st: Dictionary = stats[att.team]
	st["shots"] += 1
	var to := tgt.node.position + Vector3(0, 0.9, 0)
	if not hit:
		to += Vector3(randf_range(-0.8, 0.8), randf_range(-0.3, 0.5), randf_range(-0.8, 0.8))
	# Retroceso del arma, fogonazo en la boca del cañón y proyectil desde ahí.
	var delay := 0.08
	if att.anim != null and att.anim.current_animation == "cover_shoot" and att.anim.is_playing() \
			and att.anim.current_animation_position > 0.15:
		delay = 0.1  # ráfaga: ya está asomado, no se vuelve a agachar entre disparos
	elif _stance(att) == "crouch" and att.anim != null and att.anim.has_animation("cover_shoot"):
		_play(att, "cover_shoot", 0.12)
		delay = COVER_PEEK_DELAY
	else:
		_play(att, "shoot", 0.05)
	if att.anim != null:
		await get_tree().create_timer(delay, false).timeout
	if not units.has(att):
		return 0  # murió en vigilancia mientras apuntaba
	var muzzle := _muzzle(att)
	_muzzle_flash(att, (to - muzzle).normalized())
	audio.shot(att.weapon, muzzle)
	await _fire_projectile(att, muzzle, to, hit)
	if not hit:
		message = "%s falla a %s (%d%%)." % [att.uname, tgt.uname, chance]
		_log(message, att.team)
		_float_text(tgt.node.position + Vector3(0, 2.3, 0), "FALLO", Color.WHITE)
		return 0
	st["hits"] += 1
	st["dmg"] += mini(dmg, maxi(tgt.hp, 0))
	tgt.hp -= dmg
	message = "%s acierta a %s (%d%%): -%d HP." % [att.uname, tgt.uname, chance, dmg]
	_log(message, att.team)
	_float_text(tgt.node.position + Vector3(0, 2.3, 0), "-%d" % dmg, Color(1, 0.3, 0.3))
	if tgt.hp > 0:
		_react_hit(tgt, att.node.global_position)
	if tgt.model != null and tgt.anim != null:
		await get_tree().create_timer(0.17, false).timeout
	else:
		var punch := create_tween()
		punch.tween_property(tgt.node, "scale", Vector3(1.2, 1.2, 1.2), 0.07)
		punch.tween_property(tgt.node, "scale", Vector3.ONE, 0.1)
		await punch.finished
	if tgt.hp <= 0:
		st["kills"] += 1
		await _kill(tgt, att.node.global_position)
		return 2
	return 1


func _refund_kill(att: Unit, tgt: Unit) -> void:
	# Mecánica "ejecución": una baja devuelve un punto de acción.
	att.ap = mini(att.ap + 1, MAX_AP + 1)
	message += " ¡%s eliminado! +1 AP." % tgt.uname


func do_shoot(att: Unit, tgt: Unit, aim_bonus: int = 0, dmg_bonus: int = 0, cost: int = 1) -> void:
	att.ap -= cost
	var r: int = await _shot(att, tgt, aim_bonus, dmg_bonus)
	if r == 2:
		_refund_kill(att, tgt)
	refresh()
	_check_end()


func do_burst(att: Unit, tgt: Unit) -> void:
	att.ap -= 2
	var hits := 0
	var killed := false
	for i in 3:
		var r: int = await _shot(att, tgt, -20, 0)
		if r >= 1:
			hits += 1
		if r == 2:
			killed = true
			break
	message = "Ráfaga de %s: %d impacto(s)." % [att.uname, hits]
	_log(message, att.team)
	if killed:
		_refund_kill(att, tgt)
	refresh()
	_check_end()


func do_grenade(att: Unit, tile: Vector2i) -> void:
	att.ap -= 1
	_face(att, tile)
	var center := _tile_to_world(tile)
	if att.anim != null and att.anim.has_animation("throw"):
		_play(att, "throw", 0.1)
		await get_tree().create_timer(THROW_RELEASE_DELAY, false).timeout
	audio.play_at("throw", att.node.position + Vector3(0, 1.2, 0), -2.0)
	await _fly(att.node.position + Vector3(0, 1.0, 0), center + Vector3(0, 0.3, 0), 0.12, Color(0.4, 1.0, 0.4), 0.4)
	audio.play_at("explosion", center, 3.0, 1.0, 0.08)
	var ex := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	ex.mesh = sm
	ex.material_override = _glow_mat(Color(1.0, 0.5, 0.1), 0.6)
	ex.position = center + Vector3(0, 0.5, 0)
	ex.scale = Vector3(0.3, 0.3, 0.3)
	add_child(ex)
	var tw := create_tween()
	tw.tween_property(ex, "scale", Vector3(3.0, 3.0, 3.0), 0.25)
	await tw.finished
	ex.queue_free()
	var victims := units.filter(func(x: Unit) -> bool: return absi(x.pos.x - tile.x) <= 1 and absi(x.pos.y - tile.y) <= 1)
	var names: Array[String] = []
	for v: Unit in victims:
		if v.team != att.team:
			stats[att.team]["dmg"] += mini(3, maxi(v.hp, 0))
		v.hp -= 3
		names.append(v.uname)
		_float_text(v.node.position + Vector3(0, 2.3, 0), "-3", Color(1, 0.5, 0.2))
		if v.hp > 0:
			_react_hit(v, center)
	for v: Unit in victims:
		if v.hp <= 0:
			if v.team != att.team:
				stats[att.team]["kills"] += 1
			await _kill(v, center)
	message = "%s lanza una granada: %s." % [att.uname, ", ".join(names) if not names.is_empty() else "sin víctimas"]
	_log(message, att.team)
	refresh()
	_check_end()


func do_heal(healer: Unit, ally: Unit) -> void:
	healer.ap -= 1
	var amount := mini(3, ally.max_hp - ally.hp)
	ally.hp += amount
	_face(healer, ally.pos)
	_float_text(ally.node.position + Vector3(0, 2.3, 0), "+%d" % amount, Color(0.4, 1.0, 0.5))
	audio.play_at("heal", ally.node.position + Vector3(0, 1.0, 0), -2.0)
	message = "%s cura %d HP a %s." % [healer.uname, amount, ally.uname]
	_log(message, healer.team)
	await get_tree().create_timer(0.4, false).timeout
	refresh()


## Dirección en que sale despedida la sangre: lejos de donde viene el golpe.
func _away(u: Unit, from: Vector3) -> Vector3:
	var d := Vector3(0, 0, 1)
	if from != Vector3.INF:
		d = u.node.global_position - from
		d.y = 0.0
		d = d.normalized() if d.length() > 0.01 else Vector3(0, 0, 1)
	return d


func _blood_mat() -> StandardMaterial3D:
	if _blood_material == null:
		_blood_material = StandardMaterial3D.new()
		_blood_material.albedo_color = Color(0.45, 0.02, 0.02)
		_blood_material.roughness = 0.9
		_blood_material.metallic_specular = 0.0
	return _blood_material


## Salpicadura de gotas rojas (partículas) y manchas en el suelo.
func _blood_burst(pos: Vector3, dir: Vector3, amount: int, power: float = 1.0) -> void:
	if not settings.blood:
		return
	var p := CPUParticles3D.new()
	var drop := SphereMesh.new()
	drop.radius = 0.016
	drop.height = 0.032
	drop.radial_segments = 6
	drop.rings = 3
	drop.material = _blood_mat()
	p.mesh = drop
	p.amount = amount
	p.lifetime = 0.8
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = (dir + Vector3(0, 0.55, 0)).normalized()
	p.spread = 38.0
	p.initial_velocity_min = 1.8 * power
	p.initial_velocity_max = 4.6 * power
	p.gravity = Vector3(0, -11.0, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.5
	p.position = pos
	add_child(p)
	p.emitting = true
	get_tree().create_timer(1.2, false).timeout.connect(p.queue_free)
	# Gotas que quedan en el suelo, en la dirección de salida.
	var floor_pos := Vector3(pos.x, 0.0, pos.z)
	for i in maxi(2, int(amount / 8.0)):
		var r := randf_range(0.25, 1.1) * power
		var side := Vector3(-dir.z, 0, dir.x) * randf_range(-0.45, 0.45)
		_blood_spot(floor_pos + dir * r + side, randf_range(0.05, 0.16) * power)


func _blood_spot(pos: Vector3, radius: float) -> void:
	if not settings.blood:
		return
	if corpse_root == null:
		return
	var m := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.005
	cyl.radial_segments = 10
	cyl.rings = 1
	cyl.material = _blood_mat()
	m.mesh = cyl
	m.position = Vector3(pos.x, 0.025, pos.z)
	m.scale = Vector3(randf_range(0.8, 1.4), 1.0, randf_range(0.8, 1.4))
	m.rotation.y = randf() * TAU
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	corpse_root.add_child(m)


## Charco bajo el cuerpo caído; crece mientras termina la animación de muerte.
func _blood_pool(u: Unit, death: String, length: float) -> void:
	if not settings.blood:
		return
	var b := u.node.global_transform.basis
	var off := Vector3.ZERO
	match death:
		"die":
			off = b.z * 0.55  # cae hacia atrás
		"die_fwd":
			off = -b.z * 0.55
		_:
			off = b.x * 0.15
	var m := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.5
	cyl.height = 0.006
	cyl.radial_segments = 20
	cyl.rings = 1
	cyl.material = _blood_mat()
	m.mesh = cyl
	m.position = Vector3(u.node.global_position.x + off.x, 0.03, u.node.global_position.z + off.z)
	m.rotation.y = randf() * TAU
	m.scale = Vector3(0.05, 1.0, 0.05)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	corpse_root.add_child(m)
	var tw := create_tween()
	tw.tween_interval(length * 0.4)
	tw.tween_property(m, "scale", Vector3(randf_range(0.9, 1.25), 1.0, randf_range(0.8, 1.1)), 2.2) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## Animación de muerte según de dónde viene el golpe: de frente cae hacia atrás, por la espalda
## de bruces y de costado gira y cae de lado.
func _death_anim(u: Unit, from: Vector3) -> String:
	if from == Vector3.INF or u.anim == null:
		return "die"
	var d := from - u.node.global_position
	d.y = 0.0
	if d.length() < 0.01:
		return "die"
	var dot := (-u.node.global_transform.basis.z).dot(d.normalized())
	var want := "die" if dot > 0.35 else ("die_fwd" if dot < -0.35 else "die_side")
	return want if u.anim.has_animation(want) else "die"


func _kill(u: Unit, from: Vector3 = Vector3.INF) -> void:
	units.erase(u)
	_log("%s eliminado." % u.uname, 1 - u.team)
	if u == selected:
		selected = null
	if u.anim != null and u.anim.has_animation("die"):
		# Cae con la animación, se queda un momento en el suelo y se hunde sin bloquear el juego.
		u.label.visible = false
		var death := _death_anim(u, from)
		_arm_ik_to(u, 0.0, 0.08)
		u.anim.play(death, 0.05)
		var at := u.node.global_position + Vector3(0, 1.0, 0)
		audio.play_at("hit_body", at, 0.0)
		audio.death_cry(at, _voice_pitch(u))
		get_tree().create_timer(u.anim.get_animation(death).length * 0.8, false).timeout.connect(
			func() -> void: audio.play_at("body_fall", at - Vector3(0, 0.9, 0), -2.0))
		_blood_burst(u.node.global_position + Vector3(0, 1.0, 0), _away(u, from), 34, 1.25)
		_flash_unit(u)
		# El cuerpo se queda en el suelo, con un charco que se va extendiendo.
		var length := u.anim.get_animation(death).length
		u.node.reparent(corpse_root, true)
		_blood_pool(u, death, length)
		await get_tree().create_timer(length * 0.95, false).timeout
		return
	_blood_burst(u.node.global_position + Vector3(0, 0.8, 0), _away(u, from), 20, 1.0)
	audio.death_cry(u.node.global_position + Vector3(0, 1.0, 0), _voice_pitch(u))
	var tw := create_tween()
	tw.tween_property(u.node, "scale", Vector3(0.01, 0.01, 0.01), 0.3)
	await tw.finished
	u.node.queue_free()


func _check_end() -> void:
	if game_over:
		return
	var players := units.filter(func(u: Unit) -> bool: return u.team == 0)
	var enemies := units.filter(func(u: Unit) -> bool: return u.team == 1)
	if enemies.is_empty():
		game_over = true
		message = "¡VICTORIA!"
		_log("¡VICTORIA!", 2)
		_campaign_mark_done()
		_schedule_end_screen("VICTORIA", Color(0.45, 1.0, 0.55), true)
	elif players.is_empty():
		game_over = true
		message = "DERROTA."
		_log("DERROTA.", 2)
		_schedule_end_screen("DERROTA", Color(1.0, 0.40, 0.40))


# ---------- Habilidades (control del jugador) ----------

func _activate_skill() -> void:
	_close_wheel()
	if not _can_act() or selected == null:
		return
	action_mode = ""
	if skill_mode:
		skill_mode = false
		message = "%s seleccionado (AP %d)." % [selected.uname, selected.ap]
		refresh()
		return
	var s: Dictionary = SKILLS[selected.skill]
	if selected.cd > 0:
		message = "%s en enfriamiento (%d turnos)." % [s["name"], selected.cd]
	elif selected.ap < s["ap"]:
		message = "No hay AP suficientes (%s cuesta %d)." % [s["name"], s["ap"]]
	else:
		skill_mode = true
		message = s["hint"]
	refresh()


func _do_overwatch() -> void:
	_close_wheel()
	if not _can_act() or selected == null:
		return
	action_mode = ""
	if selected.ap < 1 or selected.watch:
		message = "No se puede activar Vigilancia."
		refresh()
		return
	selected.ap -= 1
	selected.watch = true
	audio.play("overwatch", -4.0)
	skill_mode = false
	message = "%s queda en vigilancia." % selected.uname
	_log(message, 0)
	refresh()


func _on_end_pressed() -> void:
	if _can_act():
		end_player_turn()


func _use_skill_on(tile: Vector2i) -> void:
	var s: Dictionary = SKILLS[selected.skill]
	var clicked := unit_at(tile)
	var ok := false
	match selected.skill:
		"granada":
			if manhattan(selected.pos, tile) <= GRENADE_RANGE and has_los(selected.pos, tile):
				ok = true
				busy = true
				await do_grenade(selected, tile)
		"certero":
			if clicked != null and clicked.team == 1 and can_shoot(selected, clicked):
				ok = true
				busy = true
				await do_shoot(selected, clicked, 40, 2, 2)
		"rafaga":
			if clicked != null and clicked.team == 1 and can_shoot(selected, clicked):
				ok = true
				busy = true
				await do_burst(selected, clicked)
		"carrera":
			if clicked == null and reachable(selected, DASH_RANGE).has(tile):
				ok = true
				busy = true
				message = "%s corre." % selected.uname
				await do_move(selected, tile)
		"botiquin":
			if clicked != null and clicked.team == 0 and clicked.hp < clicked.max_hp and manhattan(selected.pos, tile) <= HEAL_RANGE:
				ok = true
				busy = true
				await do_heal(selected, clicked)
	if ok:
		if selected != null:
			_log("%s usa %s." % [selected.uname, s["name"]], 0)
			selected.cd = s["cd"]
		skill_mode = false
	else:
		message = "Objetivo no válido para %s." % s["name"]
	busy = false
	refresh()


# ---------- Turnos ----------

func end_player_turn() -> void:
	_close_wheel()
	player_turn = false
	busy = true
	selected = null
	skill_mode = false
	action_mode = ""
	message = "Turno enemigo..."
	_log("Turno enemigo.", 2)
	refresh()
	audio.play("turn_start", -6.0, 0.78)
	await _show_turn_banner(false)  # los enemigos actúan cuando ya se leyó el aviso
	for e in units.filter(func(u: Unit) -> bool: return u.team == 1):
		if game_over:
			break
		if units.has(e):
			await _enemy_act(e)
	busy = false
	if game_over:
		refresh()
		return
	for u in units:
		u.ap = MAX_AP
		if u.team == 0:
			u.watch = false  # la vigilancia enemiga se mantiene durante tu turno
			if u.cd > 0:
				u.cd -= 1
	player_turn = true
	turn_number += 1
	audio.play("turn_start", -6.0)
	_log("— Turno %d —" % turn_number, 2)
	message = "Tu turno."
	refresh()
	_show_turn_banner(true)


func _enemy_act(e: Unit) -> void:
	e.ap = MAX_AP
	e.watch = false
	if e.cd > 0:
		e.cd -= 1
	while e.ap > 0 and not game_over and units.has(e):
		await get_tree().create_timer(0.4, false).timeout
		var act := _ai_choose(e)
		match act["type"]:
			"shoot":
				if act.has("skill"):
					_log("%s usa %s." % [e.uname, SKILLS[e.skill]["name"]], 1)
					e.cd = SKILLS[e.skill]["cd"]
				await do_shoot(e, act["target"], act["aim"], act["dmg"], act["cost"])
			"burst":
				_log("%s usa %s." % [e.uname, SKILLS[e.skill]["name"]], 1)
				e.cd = SKILLS[e.skill]["cd"]
				await do_burst(e, act["target"])
			"grenade":
				_log("%s usa %s." % [e.uname, SKILLS[e.skill]["name"]], 1)
				e.cd = SKILLS[e.skill]["cd"]
				await do_grenade(e, act["tile"])
			"heal":
				_log("%s usa %s." % [e.uname, SKILLS[e.skill]["name"]], 1)
				e.cd = SKILLS[e.skill]["cd"]
				await do_heal(e, act["target"])
			"move":
				if act["dash"]:
					_log("%s usa %s." % [e.uname, SKILLS[e.skill]["name"]], 1)
					e.cd = SKILLS[e.skill]["cd"]
					message = "%s corre." % e.uname
				else:
					message = "%s se reposiciona." % e.uname
				await do_move(e, act["tile"])
			"watch":
				e.ap -= 1
				e.watch = true
				audio.play_at("overwatch", e.node.position + Vector3(0, 1.2, 0), -6.0)
				message = "%s queda en vigilancia." % e.uname
				_log(message, 1)
				refresh()
			_:
				e.ap = 0


# ---------- Inteligencia artificial enemiga ----------
# La IA evalúa candidatos (disparos, habilidades, movimientos), les pone un puntaje y
# ejecuta el mejor. El nivel (ai_level) decide cuánto "piensa":
#   0 = básica: mejor probabilidad de acierto, habilidades solo 35% de las veces,
#       se acerca a la cobertura más cercana. Con algo de azar.
#   1 = táctica: valora bajas y daño esperado, siempre usa habilidades útiles,
#       busca cobertura y mantiene la distancia ideal de su clase.
#   2 = experta: además prioriza objetivos valiosos o heridos (fuego concentrado),
#       busca flanquear, evita casillas donde recibiría mucho daño o la vigilancia
#       enemiga, y usa Vigilancia cuando no tiene nada mejor que hacer.

func _ai_choose(e: Unit) -> Dictionary:
	var level := ai_level
	var players := units.filter(func(u: Unit) -> bool: return u.team == 0)
	if players.is_empty():
		return {"type": "none"}
	var use_skills := level >= 1 or randf() < 0.35
	var noise: float = [0.15, 0.3, 0.0][level]
	var cands: Array[Dictionary] = []

	for p: Unit in players:
		if not can_shoot(e, p):
			continue
		cands.append({"type": "shoot", "target": p, "aim": 0, "dmg": 0, "cost": 1,
			"score": _shot_value(e, p, 0, 0, 1, level)})
		if use_skills and e.cd == 0 and e.ap >= 2:
			if e.skill == "certero":
				cands.append({"type": "shoot", "target": p, "aim": 40, "dmg": 2, "cost": 2, "skill": true,
					"score": _shot_value(e, p, 40, 2, 1, level) / 2.0 * 1.25})
			elif e.skill == "rafaga":
				cands.append({"type": "burst", "target": p, "cost": 2,
					"score": _shot_value(e, p, -20, 0, 3, level) / 2.0 * 1.25})

	if use_skills and e.skill == "botiquin" and e.cd == 0 and e.ap >= 1:
		for a: Unit in units:
			if a.team != 1 or a.hp >= a.max_hp or manhattan(e.pos, a.pos) > HEAL_RANGE:
				continue
			var missing := a.max_hp - a.hp
			var ratio := a.hp / float(a.max_hp)
			var worth := false
			match level:
				0:
					worth = ratio <= 0.5
				1:
					worth = missing >= 2
				_:
					worth = missing >= 2 or ratio <= 0.5
			if worth:
				cands.append({"type": "heal", "target": a,
					"score": minf(3.0, float(missing)) * 1.2 + (1.0 - ratio) * 3.0})

	if use_skills and e.skill == "granada" and e.cd == 0 and e.ap >= 1:
		var g := _best_grenade(e, level)
		if not g.is_empty():
			cands.append(g)

	if not cands.is_empty():
		var best: Dictionary = cands[0]
		var best_s := -1.0e9
		for c in cands:
			var s: float = c["score"] + randf() * noise
			if s > best_s:
				best_s = s
				best = c
		var threshold: float = [0.0, 0.8, 1.2][level]
		if best_s >= threshold:
			return best

	# Sin un ataque que valga la pena: reposicionarse (con Carrera si la tiene lista).
	var dash := level >= 1 and e.skill == "carrera" and e.cd == 0 and e.ap >= 1
	var reach := reachable(e, DASH_RANGE) if dash else reachable(e)
	var cur_score := _tile_score(e, e.pos, level, players)
	var best_tile := e.pos
	var best_score := cur_score
	for t in reach:
		var ts := _tile_score(e, t, level, players)
		if ts > best_score:
			best_score = ts
			best_tile = t
	if best_tile != e.pos and (level == 0 or best_score - cur_score >= 0.5):
		return {"type": "move", "tile": best_tile, "dash": dash and reach[best_tile] > e.move_range}
	if level >= 2 and e.ap >= 1 and not e.watch:
		return {"type": "watch"}
	return {"type": "none"}


## Valor de disparar a un objetivo (shots = disparos de la acción, p. ej. 3 en ráfaga).
func _shot_value(e: Unit, p: Unit, aim_b: int, dmg_b: int, shots: int, level: int) -> float:
	var c := hit_chance(e, p, aim_b) / 100.0
	var dmg := e.dmg + dmg_b
	if level == 0:
		return c * dmg
	var expected := minf(shots * c * dmg, float(p.hp))
	var hits_needed := ceili(p.hp / float(dmg))
	var kill_p := _p_at_least(shots, hits_needed, c)
	var v := expected + 3.0 * kill_p
	if level >= 2:
		var ratio := p.hp / float(p.max_hp)
		v += float(CLASS_VALUE.get(p.cls, 1.0)) * 0.8 + (1.0 - ratio) * 1.5 + kill_p
	return v


## Probabilidad de acertar al menos k de n disparos independientes con probabilidad c.
func _p_at_least(n: int, k: int, c: float) -> float:
	if k > n:
		return 0.0
	var total := 0.0
	for i in range(k, n + 1):
		var binom := 1.0
		for j in i:
			binom = binom * (n - j) / (j + 1)
		total += binom * pow(c, i) * pow(1.0 - c, n - i)
	return total


## Mejor casilla para lanzar una granada, o {} si ninguna supera el umbral del nivel.
func _best_grenade(e: Unit, level: int) -> Dictionary:
	var best := {}
	var best_val := 0.0
	var need: float = [2.0, 3.0, 3.0][level]
	for x in W:
		for y in H:
			var tile := Vector2i(x, y)
			if manhattan(e.pos, tile) > GRENADE_RANGE or not has_los(e.pos, tile):
				continue
			if absi(e.pos.x - x) <= 1 and absi(e.pos.y - y) <= 1:
				continue  # nunca se la lanza a sí mismo
			var val := 0.0
			var friendly := 0.0
			for u in units:
				if absi(u.pos.x - x) > 1 or absi(u.pos.y - y) > 1:
					continue
				var worth := minf(3.0, float(u.hp)) + (3.0 if u.hp <= 3 else 0.0)
				if u.team == 0:
					val += worth
				else:
					friendly += worth
			if level >= 1:
				val -= friendly * 1.2
			if val >= need and val > best_val:
				best_val = val
				best = {"type": "grenade", "tile": tile, "score": val}
	return best


## Puntaje de una casilla para reposicionarse (mayor = mejor).
func _tile_score(e: Unit, t: Vector2i, level: int, players: Array) -> float:
	var nearest := 99
	for p: Unit in players:
		nearest = mini(nearest, manhattan(t, p.pos))
	if level == 0:
		var adj := 0
		for d in DIRS:
			if cover.has(t + d):
				adj += 1
		return -nearest * 10.0 + adj * 3.0
	# Nivel 1+: se evalúa como si la unidad estuviera ya en la casilla.
	var saved := e.pos
	e.pos = t
	var cover_sum := 0.0
	var incoming := 0.0
	var watched := 0.0
	var shot_best := 0.0
	var flank := false
	for p: Unit in players:
		cover_sum += cover_level(p, e)
		if can_shoot(p, e):
			incoming += hit_chance(p, e) / 100.0 * p.dmg
			if p.watch:
				watched += 1.0
		if can_shoot(e, p):
			shot_best = maxf(shot_best, hit_chance(e, p) / 100.0 * minf(float(e.dmg), float(p.hp)))
			if cover_level(e, p) == 0:
				flank = true
	e.pos = saved
	var ideal: int = e.rng - 2 if e.cls == "Francotirador" else int(IDEAL_DIST.get(e.cls, 5))
	var score := shot_best * 8.0 + cover_sum / players.size() * 5.0 - absi(nearest - ideal) * 2.0
	if e.cls == "Apoyo":
		# El sanitario acompaña al aliado más herido.
		var wounded: Unit = null
		for a in units:
			if a.team == 1 and a != e and a.hp < a.max_hp:
				if wounded == null or a.hp / float(a.max_hp) < wounded.hp / float(wounded.max_hp):
					wounded = a
		if wounded != null:
			score -= manhattan(t, wounded.pos) * 2.0
	if level >= 2:
		if flank:
			score += 6.0
		score -= incoming * 1.5
		score -= watched * 6.0
	return score


# ---------- Entrada ----------

func _mouse_tile(mp: Vector2 = Vector2(-1, -1)) -> Vector2i:
	if mp.x < 0:
		mp = get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(mp)
	var dir := cam.project_ray_normal(mp)
	var hit = Plane(Vector3.UP, 0.5).intersects_ray(from, dir)
	if hit == null:
		return Vector2i(-1, -1)
	return Vector2i(floori(hit.x + W / 2.0), floori(hit.z + H / 2.0))


func _toggle_fullscreen() -> void:
	settings.window_mode = 0 if settings.window_mode > 0 else 1
	settings.apply_display()
	settings.save_cfg()
	if options.visible:
		options._refresh()


func _cancel_action() -> bool:
	"""Cancela la rueda, la habilidad o el modo activo. Devuelve true si había algo que cancelar."""
	if wheel_open:
		_close_wheel()
		return true
	if (skill_mode or action_mode != "") and not busy:
		skill_mode = false
		action_mode = ""
		message = "Acción cancelada."
		refresh()
		return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_F11:
		_toggle_fullscreen()  # funciona también en el menú
		return
	if in_menu:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			if mission_layer.visible:
				_show_title()
			elif menu_layer.visible:
				_squad_back()
			elif brief_layer.visible:
				_briefing_back()
		return
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_R:
				_open_pause("restart")
			KEY_SPACE:
				if _can_act():
					end_player_turn()
			KEY_1:
				_activate_skill()
			KEY_2:
				_do_overwatch()
			KEY_F:
				_focus_selected()
			KEY_TAB:
				if wheel_open:
					_close_wheel()
				else:
					_open_wheel()
			KEY_ESCAPE:
				if not _cancel_action():
					_open_pause()
	elif event is InputEventMouseMotion:
		if mid_drag:  # rotar (horizontal) e inclinar (vertical)
			cam_yaw_t -= event.relative.x * 0.3 * settings.cam_speed
			cam_pitch_t = clampf(cam_pitch_t + event.relative.y * 0.2, CAM_PITCH_MIN, CAM_PITCH_MAX)
		elif left_down:
			if not left_dragging and event.position.distance_to(left_press_pos) > 7.0:
				left_dragging = true
				_update_cursor()
			if left_dragging:  # arrastra el terreno: la cámara va al revés que el mouse
				var px := cam_dist * 0.0021
				cam_pos_t -= _cam_basis() * Vector3(event.relative.x, 0, event.relative.y) * px
				return
		var t := _mouse_tile(event.position)
		if t != hover:
			hover = t
			refresh()
	elif event is InputEventMouseButton and not event.pressed:
		match event.button_index:
			MOUSE_BUTTON_MIDDLE:
				mid_drag = false
				_update_cursor()
			MOUSE_BUTTON_LEFT:
				var was_click := left_down and not left_dragging
				left_down = false
				left_dragging = false
				_update_cursor()
				if was_click:
					_click(_mouse_tile(event.position))
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				cam_dist_t = maxf(8.0, cam_dist_t - 1.6)
			MOUSE_BUTTON_WHEEL_DOWN:
				cam_dist_t = minf(cam_max, cam_dist_t + 1.6)
			MOUSE_BUTTON_MIDDLE:
				mid_drag = true
				_update_cursor()
			MOUSE_BUTTON_RIGHT:
				if busy or not _can_act():
					return
				if _cancel_action():
					return
				# Clic derecho sobre un soldado propio: lo selecciona y abre su rueda
				var t := _mouse_tile()
				var u := unit_at(t)
				if u != null and u.team == 0:
					selected = u
					audio.play("ui_select", -8.0)
					message = "%s seleccionado (AP %d)." % [u.uname, u.ap]
				_open_wheel(selected != null and t == selected.pos)
			MOUSE_BUTTON_LEFT:
				left_down = true
				left_dragging = false
				left_press_pos = event.position


func _click(tile: Vector2i) -> void:
	if not _can_act() or not in_bounds(tile):
		return
	if skill_mode and selected != null:
		await _use_skill_on(tile)
		return
	var clicked := unit_at(tile)
	if clicked != null and clicked.team == 0:
		selected = clicked
		audio.play("ui_select", -8.0)
		action_mode = ""
		message = "%s seleccionado (AP %d)." % [clicked.uname, clicked.ap]
		refresh()
		return
	if selected == null or selected.ap <= 0:
		return
	if action_mode == "move" and clicked != null:
		message = "Modo Mover: elige una casilla libre (ESC cancela)."
		refresh()
		return
	if action_mode == "shoot" and (clicked == null or clicked.team != 1):
		message = "Modo Disparar: elige un enemigo a tiro (ESC cancela)."
		refresh()
		return
	busy = true
	if clicked != null and clicked.team == 1:
		if can_shoot(selected, clicked):
			await do_shoot(selected, clicked)
			action_mode = ""
		else:
			message = "Objetivo fuera de alcance o sin línea de visión."
	elif clicked == null and reachable(selected).has(tile):
		message = "%s se mueve." % selected.uname
		await do_move(selected, tile)
		action_mode = ""
	busy = false
	refresh()


# ---------- Registro, estadísticas, menú de pausa y fin de misión ----------

func _log(text: String, side: int = 2) -> void:
	battle_log.append({"turn": turn_number, "side": side, "text": text})


func _reset_stats() -> void:
	stats = {0: {"shots": 0, "hits": 0, "dmg": 0, "kills": 0}, 1: {"shots": 0, "hits": 0, "dmg": 0, "kills": 0}}
	battle_log.clear()
	turn_number = 1


func _stats_bbcode() -> String:
	var me: Dictionary = stats[0]
	var en: Dictionary = stats[1]
	var acc := int(round(100.0 * float(me["hits"]) / maxf(1.0, float(me["shots"]))))
	var allies := units.filter(func(u: Unit) -> bool: return u.team == 0).size()
	var foes := units.filter(func(u: Unit) -> bool: return u.team == 1).size()
	var diff_name: String = DIFFICULTY[mission_diff]["name"]
	var mname: String = str(current_mission.get("nombre", ""))
	var total_allies: int = mission_info.get("allies", SQUAD_SIZE)
	var total_foes: int = mission_info.get("enemies", foes)
	return ("[b]Misión:[/b] %s\n[b]Dificultad:[/b] %s      [b]Turno:[/b] %d\n[b]Tu escuadra:[/b] %d de %d con vida      [b]Enemigos:[/b] %d de %d con vida\n\n"
		+ "[b]Tus disparos:[/b] %d  (%d impactos, %d%% de acierto)\n[b]Daño causado:[/b] %d      [b]Bajas enemigas:[/b] %d\n"
		+ "[b]Daño recibido:[/b] %d      [b]Bajas propias:[/b] %d") % [
		mname, diff_name, turn_number, allies, total_allies, foes, total_foes, me["shots"], me["hits"], acc,
		me["dmg"], me["kills"], en["dmg"], en["kills"]]


func _log_bbcode() -> String:
	var out := ""
	for e in battle_log:
		var side: int = e["side"]
		if (log_filter == 1 and side != 0) or (log_filter == 2 and side != 1):
			continue
		var col := "#8ecbff" if side == 0 else ("#ff9a8a" if side == 1 else "#b0b0b0")
		out += "[color=#777777]T%d[/color]  [color=%s]%s[/color]\n" % [e["turn"], col, e["text"]]
	if out == "":
		out = "[color=#888888](sin eventos para este filtro)[/color]"
	return out


func _refresh_log() -> void:
	log_view.text = _log_bbcode()
	log_status.text = ""
	_scroll_log_bottom.call_deferred()


func _scroll_log_bottom() -> void:
	log_view.scroll_to_line(maxi(0, log_view.get_line_count() - 1))


func _set_log_filter(idx: int) -> void:
	log_filter = idx
	_refresh_log()


func _save_log() -> void:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var path := "user://registro_%s.txt" % stamp
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		log_status.text = "No se pudo guardar el registro."
		return
	f.store_line("Registro de la partida - %s" % stamp)
	for e in battle_log:
		var who := "Tú" if e["side"] == 0 else ("Enemigo" if e["side"] == 1 else "Sistema")
		f.store_line("T%d [%s] %s" % [e["turn"], who, e["text"]])
	f.close()
	log_status.text = "Guardado en: " + ProjectSettings.globalize_path(path)


func _open_user_folder() -> void:
	OS.shell_show_in_file_manager(ProjectSettings.globalize_path("user://"))


# --- construcción de la interfaz

func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.10, 0.97)
	sb.border_color = Color(0.35, 0.50, 0.70, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(26)
	return sb


func _pbtn(text: String, cb: Callable, w: float = 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 42)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 18)
	_style_button(b)
	b.pressed.connect(func() -> void: audio.play("ui_click", -6.0))
	b.pressed.connect(cb)
	return b


func _plabel(text: String, size: int = 16, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _page(holder: Control, key: String, title: String) -> VBoxContainer:
	var pg := VBoxContainer.new()
	pg.add_theme_constant_override("separation", 10)
	pg.visible = false
	var tl := _plabel(title, 32)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pg.add_child(tl)
	holder.add_child(pg)
	pause_pages[key] = pg
	return pg


func _back_button() -> Button:
	return _pbtn("Volver", func() -> void: _show_pause_page("main"))


func _build_pause() -> void:
	pause_layer = CanvasLayer.new()
	pause_layer.layer = 20
	pause_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED  # solo responde con el juego en pausa
	pause_layer.visible = false
	add_child(pause_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.74)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)
	var holder := VBoxContainer.new()
	holder.custom_minimum_size = Vector2(700, 0)
	panel.add_child(holder)

	# Principal
	var pg := _page(holder, "main", "PAUSA")
	pg.add_child(_pbtn("Continuar", _close_pause))
	pg.add_child(_pbtn("Reiniciar misión", func() -> void: _show_pause_page("restart")))
	pg.add_child(_pbtn("Registro de la partida", func() -> void: _show_pause_page("log")))
	pg.add_child(_pbtn("Estado de la misión", func() -> void: _show_pause_page("status")))
	pg.add_child(_pbtn("Opciones", func() -> void:
		pause_layer.visible = false
		options.open(func() -> void:
			pause_layer.visible = true
			_show_pause_page("main"))))
	pg.add_child(_pbtn("Ayuda y controles", func() -> void: _show_pause_page("help")))
	pg.add_child(HSeparator.new())
	pg.add_child(_pbtn("Menú principal", func() -> void: _ask("¿Volver al menú principal? Se pierde la misión en curso.", _go_home)))
	pg.add_child(_pbtn("Abandonar misión", func() -> void: _ask("¿Abandonar la misión? Contará como derrota.", _abandon)))
	pg.add_child(_pbtn("Salir del juego", func() -> void: _ask("¿Cerrar el juego?", _quit_game)))

	# Reiniciar
	pg = _page(holder, "restart", "REINICIAR MISIÓN")
	pg.add_child(_plabel("Se pierde el progreso de la misión actual.", 16, Color(0.8, 0.8, 0.85)))
	pg.add_child(_pbtn("Mismo mapa y mismos enemigos", func() -> void: _restart_mission(true)))
	pg.add_child(_pbtn("Mapa nuevo", func() -> void: _restart_mission(false)))
	pg.add_child(_pbtn("Cancelar", func() -> void: _show_pause_page("main")))

	# Confirmación genérica
	pg = _page(holder, "confirm", "¿ESTÁS SEGURO?")
	confirm_label = _plabel("", 18)
	confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pg.add_child(confirm_label)
	pg.add_child(_pbtn("Sí, continuar", _on_confirm_yes))
	pg.add_child(_pbtn("No, volver", func() -> void: _show_pause_page("main")))

	# Registro
	pg = _page(holder, "log", "REGISTRO DE LA PARTIDA")
	var frow := HBoxContainer.new()
	frow.alignment = BoxContainer.ALIGNMENT_CENTER
	frow.add_theme_constant_override("separation", 8)
	var grp := ButtonGroup.new()
	var fnames: Array[String] = ["Todo", "Mis acciones", "Enemigo"]
	for i in 3:
		var fb := _pbtn(fnames[i], func() -> void: _set_log_filter(i), 150)
		fb.toggle_mode = true
		fb.button_group = grp
		fb.button_pressed = (i == 0)
		frow.add_child(fb)
	pg.add_child(frow)
	log_view = RichTextLabel.new()
	log_view.bbcode_enabled = true
	log_view.custom_minimum_size = Vector2(700, 340)
	log_view.selection_enabled = true
	log_view.scroll_active = true
	pg.add_child(log_view)
	log_status = _plabel("", 13, Color(0.7, 0.9, 0.7))
	log_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pg.add_child(log_status)
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", 8)
	lrow.add_child(_pbtn("Guardar en archivo", _save_log, 200))
	lrow.add_child(_pbtn("Abrir carpeta", _open_user_folder, 160))
	var back := _back_button()
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lrow.add_child(back)
	pg.add_child(lrow)

	# Estado
	pg = _page(holder, "status", "ESTADO DE LA MISIÓN")
	status_view = RichTextLabel.new()
	status_view.bbcode_enabled = true
	status_view.fit_content = true
	status_view.custom_minimum_size = Vector2(700, 200)
	pg.add_child(status_view)
	pg.add_child(_back_button())

	# Ayuda
	pg = _page(holder, "help", "AYUDA Y CONTROLES")
	var help_view := RichTextLabel.new()
	help_view.bbcode_enabled = true
	help_view.text = HELP_TEXT
	help_view.custom_minimum_size = Vector2(700, 420)
	help_view.scroll_active = true
	pg.add_child(help_view)
	pg.add_child(_back_button())

	# ESC en pausa: vuelve a la página principal, o cierra el menú si ya estás en ella
	var esc := EscCatcher.new()
	esc.active = func() -> bool: return pause_open
	esc.pressed.connect(_on_pause_esc)
	pause_layer.add_child(esc)


func _focus_first_button(node: Node) -> void:
	for c in node.get_children():
		if c is Button and not (c as Button).disabled:
			(c as Button).grab_focus()
			return
		if c.get_child_count() > 0:
			_focus_first_button(c)


func _show_pause_page(page: String) -> void:
	for k in pause_pages:
		pause_pages[k].visible = (k == page)
	pause_page = page
	match page:
		"log":
			_refresh_log()
		"status":
			status_view.text = _stats_bbcode()
	_focus_first_button.call_deferred(pause_pages[page])


func _open_pause(page: String = "main") -> void:
	if pause_open or in_menu:
		return
	_close_wheel()
	pause_open = true
	get_tree().paused = true
	pause_layer.visible = true
	_show_pause_page(page)


func _close_pause() -> void:
	if not pause_open:
		return
	pause_open = false
	get_tree().paused = false
	pause_layer.visible = false
	refresh()


func _on_pause_esc() -> void:
	if pause_page == "main":
		_close_pause()
	else:
		_show_pause_page("main")


func _ask(text: String, on_yes: Callable) -> void:
	confirm_label.text = text
	confirm_yes = on_yes
	_show_pause_page("confirm")


func _on_confirm_yes() -> void:
	if confirm_yes.is_valid():
		confirm_yes.call()


## Reiniciar o volver al inicio recarga la escena: así cualquier animación o turno enemigo en curso
## se cancela sin dejar nada a medias. Las elecciones se recuerdan en _persist.
func _reload_game() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _go_home() -> void:
	_persist["pending"] = "menu"
	_reload_game()


func _restart_mission(same_map: bool) -> void:
	_persist["pending"] = "same" if same_map else "new"
	_reload_game()


func _quit_game() -> void:
	get_tree().quit()


func _abandon() -> void:
	_close_pause()
	if game_over or in_menu:
		return
	game_over = true
	message = "Misión abandonada."
	_log("Misión abandonada.", 2)
	_schedule_end_screen("MISIÓN ABANDONADA", Color(0.80, 0.80, 0.88))
	refresh()


# --- pantalla de fin de misión

func _build_end_screen() -> void:
	end_layer = CanvasLayer.new()
	end_layer.layer = 15
	end_layer.visible = false
	add_child(end_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(680, 0)
	vb.add_theme_constant_override("separation", 14)
	panel.add_child(vb)
	end_title = _plabel("", 54)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(end_title)
	end_sub = _plabel("", 16, Color(0.75, 0.75, 0.8))
	end_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(end_sub)
	vb.add_child(HSeparator.new())
	end_stats = RichTextLabel.new()
	end_stats.bbcode_enabled = true
	end_stats.fit_content = true
	end_stats.custom_minimum_size = Vector2(660, 140)
	vb.add_child(end_stats)
	end_epilogue = RichTextLabel.new()
	end_epilogue.bbcode_enabled = true
	end_epilogue.fit_content = true
	end_epilogue.custom_minimum_size = Vector2(660, 0)
	end_epilogue.add_theme_font_size_override("normal_font_size", 16)
	end_epilogue.add_theme_font_size_override("bold_font_size", 16)
	end_epilogue.visible = false
	vb.add_child(end_epilogue)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	var retry := _pbtn("Reintentar", func() -> void: _restart_mission(true), 150)
	retry.tooltip_text = "Mismo mapa y mismos enemigos"
	row.add_child(retry)
	var fresh := _pbtn("Nueva misión", func() -> void: _restart_mission(false), 150)
	fresh.tooltip_text = "Mapa y enemigos nuevos"
	row.add_child(fresh)
	btn_next = _pbtn("Siguiente misión", _next_mission, 190)
	btn_next.visible = false
	row.add_child(btn_next)
	row.add_child(_pbtn("Registro", func() -> void: _open_pause("log"), 130))
	row.add_child(_pbtn("Menú", _go_home, 110))
	vb.add_child(row)


func _schedule_end_screen(title: String, color: Color, win: bool = false) -> void:
	# Deja ver la última animación antes de mostrar el resumen
	var tm := get_tree().create_timer(1.2, false)
	tm.timeout.connect(func() -> void: _show_end_screen(title, color, win))


func _show_end_screen(title: String, color: Color, win: bool = false) -> void:
	if not game_over or in_menu:
		return
	audio.music("menu" if win else "derrota")
	_close_wheel()
	end_title.text = title
	end_title.add_theme_color_override("font_color", color)
	end_sub.text = "%s · terminada en el turno %d" % [current_mission.get("nombre", "Misión"), turn_number]
	end_stats.text = _stats_bbcode()
	# Epílogo de la misión y, en campaña, acceso a la siguiente
	var epilogue := ""
	btn_next.visible = false
	next_mission_id = ""
	if win:
		epilogue = "[i]%s[/i]" % str(current_mission.get("epilogo", "")) if str(current_mission.get("epilogo", "")) != "" else ""
		if _current_campaign().is_empty() == false:
			next_mission_id = _campaign_next_id()
			if next_mission_id != "":
				btn_next.visible = true
			else:
				epilogue += ("\n\n" if epilogue != "" else "") + "[b]¡Campaña completada![/b]"
	end_epilogue.text = epilogue
	end_epilogue.visible = epilogue != ""
	end_layer.visible = true


# ---------- Rueda de acciones ----------
# Se abre con clic derecho o Tab sobre el soldado seleccionado. Cada porción es un modo de acción:
# Disparar (arriba), Habilidad de clase (derecha), Vigilancia (abajo) y Mover (izquierda).
# Se elige con clic, o presionando el clic derecho sobre el soldado, arrastrando y soltando.

const WHEEL_R_IN := 64.0
const WHEEL_R_OUT := 152.0


func _build_wheel() -> void:
	wheel_layer = CanvasLayer.new()
	wheel_layer.layer = 6
	add_child(wheel_layer)
	wheel = Control.new()
	wheel.set_anchors_preset(Control.PRESET_FULL_RECT)
	wheel.mouse_filter = Control.MOUSE_FILTER_STOP
	wheel.visible = false
	wheel.draw.connect(_draw_wheel)
	wheel.gui_input.connect(_wheel_input)
	wheel_layer.add_child(wheel)


func _wheel_slices() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var u := selected
	if u == null:
		return out
	var sk: Dictionary = SKILLS[u.skill]
	var has_target := false
	var in_range_no_los := false
	var nearest := 9999
	for x in units:
		if x.team != 1:
			continue
		var dist := manhattan(u.pos, x.pos)
		nearest = mini(nearest, dist)
		if can_shoot(u, x):
			has_target = true
		elif dist <= u.rng:
			in_range_no_los = true
	# Por qué no se puede disparar: corto para la porción de la rueda, largo para la descripción.
	var shoot_short := "Sin AP"
	var shoot_why := "sin AP"
	if u.ap >= 1 and not has_target:
		if in_range_no_los:
			shoot_short = "Sin visión"
			shoot_why = "hay enemigos al alcance pero una cobertura alta tapa la línea de visión"
		else:
			shoot_short = "Fuera de alcance"
			shoot_why = "alcance %d y el enemigo más cercano está a %d casillas; acércate" % [u.rng, nearest]
	var cls_color: Color = CLS[u.cls]["color"]
	out.append({"id": "shoot", "name": "Disparar", "sub": "1 AP", "color": Color(1.0, 0.35, 0.30), "icon": "shoot",
		"enabled": u.ap >= 1 and has_target, "why": shoot_why, "short": shoot_short,
		"desc": "Dispara a un enemigo a tiro. Al apuntar ves su cobertura y el % de acierto. Una baja devuelve 1 AP."})
	var skill_sub := "%d AP" % int(sk["ap"])
	if u.cd > 0:
		skill_sub += "  ·  CD %d" % u.cd
	out.append({"id": "skill", "name": sk["name"], "sub": skill_sub, "color": cls_color, "icon": u.skill,
		"enabled": u.cd == 0 and u.ap >= int(sk["ap"]),
		"why": ("en enfriamiento (%d turnos)" % u.cd) if u.cd > 0 else ("necesita %d AP" % int(sk["ap"])),
		"short": ("Espera %d" % u.cd) if u.cd > 0 else ("Necesita %d AP" % int(sk["ap"])),
		"desc": sk["desc"]})
	out.append({"id": "watch", "name": "Vigilancia", "sub": "1 AP", "color": Color(0.30, 0.85, 1.0), "icon": "watch",
		"enabled": u.ap >= 1 and not u.watch, "why": "ya está en vigilancia" if u.watch else "sin AP",
		"short": "Activa" if u.watch else "Sin AP",
		"desc": "Dispara (-10 de puntería) al primer enemigo que se mueva a la vista durante su turno."})
	out.append({"id": "move", "name": "Mover", "sub": "1 AP", "color": Color(0.35, 0.60, 1.0), "icon": "move",
		"enabled": u.ap >= 1, "why": "sin AP", "short": "Sin AP",
		"desc": "Mueve al soldado hasta %d casillas. Cuesta 1 AP." % u.move_range})
	return out


func _open_wheel(drag: bool = false) -> void:
	if wheel_open or not _can_act() or selected == null:
		return
	skill_mode = false
	audio.play("ui_open", -8.0)
	var sp := cam.unproject_position(selected.node.global_position + Vector3(0, 1.0, 0))
	var vp := get_viewport().get_visible_rect().size
	var m := WHEEL_R_OUT + 24.0
	wheel_center = Vector2(clampf(sp.x, m, maxf(m, vp.x - m)), clampf(sp.y, m, maxf(m, vp.y - m)))
	wheel_open = true
	wheel_drag = drag
	wheel_hover = -1
	for x in units:
		x.label.visible = false
	wheel.pivot_offset = wheel_center
	wheel.scale = Vector2(0.85, 0.85)
	wheel.modulate.a = 0.0
	wheel.visible = true
	var tw := create_tween().set_parallel(true)
	tw.tween_property(wheel, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(wheel, "modulate:a", 1.0, 0.10)
	refresh()
	wheel.queue_redraw()


func _close_wheel() -> void:
	if not wheel_open:
		return
	wheel_open = false
	wheel_drag = false
	wheel.visible = false
	for x in units:
		x.label.visible = true
	refresh()


func _wheel_slice_at(p: Vector2) -> int:
	var d := p - wheel_center
	var dist := d.length()
	if dist < WHEEL_R_IN * 0.55 or dist > WHEEL_R_OUT + 70.0:
		return -1
	return posmod(roundi((atan2(d.y, d.x) + PI / 2.0) / (PI / 2.0)), 4)


func _wheel_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion:
		var h := _wheel_slice_at(ev.position)
		if h != wheel_hover:
			wheel_hover = h
			wheel.queue_redraw()
	elif ev is InputEventMouseButton:
		if ev.pressed:
			if ev.button_index == MOUSE_BUTTON_LEFT:
				if wheel_hover != -1:
					_wheel_pick(wheel_hover)
				else:
					_close_wheel()
			elif ev.button_index == MOUSE_BUTTON_RIGHT:
				_close_wheel()
		elif ev.button_index == MOUSE_BUTTON_RIGHT and wheel_drag:
			wheel_drag = false
			# Soltó el clic derecho tras arrastrar hasta una porción: la elige
			if wheel_hover != -1 and (ev.position - wheel_center).length() > WHEEL_R_IN:
				_wheel_pick(wheel_hover)


func _wheel_pick(idx: int) -> void:
	var slices := _wheel_slices()
	if idx < 0 or idx >= slices.size():
		return
	var s: Dictionary = slices[idx]
	if not s["enabled"]:
		message = "%s no disponible: %s." % [s["name"], s["why"]]
		hud_msg.text = message
		return
	_close_wheel()
	match s["id"]:
		"move":
			action_mode = "move"
			skill_mode = false
			message = "Mover: elige una casilla azul (ESC cancela)."
			refresh()
		"shoot":
			action_mode = "shoot"
			skill_mode = false
			message = "Disparar: elige un enemigo marcado (ESC cancela)."
			refresh()
		"skill":
			_activate_skill()
		"watch":
			_do_overwatch()


func _wheel_text(font: Font, text: String, at: Vector2, size: int, color: Color) -> void:
	var pos := Vector2(at.x - 70.0, at.y)
	wheel.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 140, size, 4, Color(0, 0, 0, 0.85))
	wheel.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 140, size, color)


func _draw_wheel() -> void:
	var sl := _wheel_slices()
	if sl.is_empty():
		return
	var c := wheel_center
	var font := wheel.get_theme_default_font()
	wheel.draw_rect(Rect2(Vector2.ZERO, wheel.size), Color(0, 0, 0, 0.28))
	for i in sl.size():
		var s: Dictionary = sl[i]
		var enabled: bool = s["enabled"]
		var col: Color = s["color"]
		var hot := i == wheel_hover
		var mid := -PI / 2.0 + i * (PI / 2.0)
		var half := PI / 4.0 - 0.045
		var fill := Color(0.16, 0.17, 0.20, 0.94)
		if enabled and hot:
			fill = Color(col.r * 0.55 + 0.10, col.g * 0.55 + 0.10, col.b * 0.55 + 0.10, 0.97)
		elif enabled:
			fill = Color(col.r * 0.22, col.g * 0.22, col.b * 0.22, 0.95)
		var r_out := WHEEL_R_OUT + (10.0 if hot and enabled else 0.0)
		var pts := PackedVector2Array()
		for k in range(17):
			var a := mid - half + 2.0 * half * k / 16.0
			pts.append(c + Vector2(cos(a), sin(a)) * r_out)
		for k in range(16, -1, -1):
			var a2 := mid - half + 2.0 * half * k / 16.0
			pts.append(c + Vector2(cos(a2), sin(a2)) * WHEEL_R_IN)
		wheel.draw_colored_polygon(pts, fill)
		var edge := col if enabled else Color(0.40, 0.40, 0.45)
		edge.a = 0.95 if hot else 0.60
		var loop := pts.duplicate()
		loop.append(pts[0])
		wheel.draw_polyline(loop, edge, 2.5 if hot else 1.5, true)
		var dir := Vector2(cos(mid), sin(mid))
		var tint := Color.WHITE if enabled else Color(0.50, 0.50, 0.55)
		# Ícono arriba, nombre y costo debajo, todo centrado en la porción
		var mid_pt := c + dir * (WHEEL_R_IN + (r_out - WHEEL_R_IN) * 0.52)
		var nm: String = s["name"]
		_draw_icon(s["icon"], mid_pt + Vector2(0, -20), 17.0, tint)
		_wheel_text(font, nm, mid_pt + Vector2(0, 11), 15 if nm.length() > 10 else 16, tint)
		# Deshabilitada: en vez del costo, el motivo (en ámbar, para que se lea que no es un error).
		var sub: String = s["sub"] if enabled else str(s.get("short", s["sub"]))
		_wheel_text(font, sub, mid_pt + Vector2(0, 28), 12,
				tint.darkened(0.12) if enabled else Color(1.0, 0.75, 0.35, 0.95))
	# Centro: nombre, puntos de acción y vida del soldado
	var u := selected
	wheel.draw_circle(c, WHEEL_R_IN - 6.0, Color(0.05, 0.06, 0.08, 0.93))
	wheel.draw_arc(c, WHEEL_R_IN - 6.0, 0.0, TAU, 48, Color(1, 1, 1, 0.28), 2.0, true)
	if u != null:
		_wheel_text(font, u.uname, c + Vector2(0, -12), 17, Color.WHITE)
		var n := maxi(MAX_AP, u.ap)
		for k in n:
			var px := c.x + (k - (n - 1) / 2.0) * 16.0
			wheel.draw_circle(Vector2(px, c.y + 6.0), 5.5, Color(1.0, 0.85, 0.25) if k < u.ap else Color(0.3, 0.3, 0.33))
		_wheel_text(font, "HP %d/%d" % [u.hp, u.max_hp], c + Vector2(0, 30), 12, Color(0.65, 0.95, 0.65))
	# Descripción de la porción bajo el cursor
	if wheel_hover >= 0 and wheel_hover < sl.size():
		var s2: Dictionary = sl[wheel_hover]
		var txt: String = s2["desc"]
		if not s2["enabled"]:
			txt = "No disponible: %s.\n%s" % [s2["why"], txt]
		var w := 400.0
		var y := c.y + WHEEL_R_OUT + 30.0
		if y + 90.0 > wheel.size.y:
			y = c.y - WHEEL_R_OUT - 100.0
		wheel.draw_rect(Rect2(c.x - w / 2.0, y, w, 74.0), Color(0, 0, 0, 0.72))
		wheel.draw_multiline_string(font, Vector2(c.x - w / 2.0 + 12.0, y + 22.0), txt, HORIZONTAL_ALIGNMENT_LEFT,
			w - 24.0, 14, -1, Color(0.95, 0.95, 0.95) if s2["enabled"] else Color(1.0, 0.65, 0.6))


func _draw_icon(kind: String, p: Vector2, r: float, col: Color) -> void:
	var w := 2.6
	match kind:
		"shoot", "certero":
			wheel.draw_arc(p, r * 0.62, 0.0, TAU, 28, col, w, true)
			for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				wheel.draw_line(p + d * r * 0.34, p + d * r * 1.0, col, w)
			wheel.draw_circle(p, r * (0.14 if kind == "shoot" else 0.26), col)
		"granada":
			wheel.draw_circle(p + Vector2(0, r * 0.15), r * 0.58, col)
			wheel.draw_rect(Rect2(p + Vector2(-r * 0.2, -r * 0.62), Vector2(r * 0.4, r * 0.28)), col)
			wheel.draw_arc(p + Vector2(r * 0.32, -r * 0.62), r * 0.22, PI, TAU * 0.95, 10, col, w, true)
		"rafaga":
			for i in 3:
				var o := Vector2((i - 1) * r * 0.55, 0)
				wheel.draw_line(p + o + Vector2(-r * 0.15, r * 0.75), p + o + Vector2(r * 0.15, -r * 0.75), col, w * 1.6)
		"carrera", "move":
			var n := 3 if kind == "carrera" else 2
			for i in n:
				var o2 := Vector2((i - (n - 1) / 2.0) * r * 0.62, 0)
				wheel.draw_polyline(PackedVector2Array([p + o2 + Vector2(-r * 0.3, -r * 0.65), p + o2 + Vector2(r * 0.3, 0),
					p + o2 + Vector2(-r * 0.3, r * 0.65)]), col, w * 1.3, true)
		"botiquin":
			wheel.draw_rect(Rect2(p + Vector2(-r * 0.22, -r * 0.7), Vector2(r * 0.44, r * 1.4)), col)
			wheel.draw_rect(Rect2(p + Vector2(-r * 0.7, -r * 0.22), Vector2(r * 1.4, r * 0.44)), col)
		"watch":
			wheel.draw_arc(p + Vector2(0, r * 0.55), r * 0.95, -PI * 0.78, -PI * 0.22, 20, col, w, true)
			wheel.draw_arc(p + Vector2(0, -r * 0.55), r * 0.95, PI * 0.22, PI * 0.78, 20, col, w, true)
			wheel.draw_circle(p, r * 0.30, col)
			wheel.draw_circle(p, r * 0.12, Color(0, 0, 0, 0.8))


# ---------- Vista ----------

func _add_marker(p: Vector2i, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.9, 0.9)
	mi.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.position = _tile_to_world(p) + Vector3(0, 0.03, 0)
	markers.add_child(mi)


func _unshaded_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _build_laser() -> void:
	laser = MeshInstance3D.new()
	laser.mesh = BoxMesh.new()
	laser.material_override = _unshaded_mat()
	laser.visible = false
	add_child(laser)
	laser_dot = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	laser_dot.mesh = sm
	laser_dot.material_override = _unshaded_mat()
	laser_dot.visible = false
	add_child(laser_dot)
	laser_label = Label3D.new()
	laser_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	laser_label.no_depth_test = true
	laser_label.pixel_size = 0.006
	laser_label.font_size = 56
	laser_label.outline_size = 14
	laser_label.visible = false
	add_child(laser_label)


func _muzzle(u: Unit) -> Vector3:
	if u.muzzle_node != null and is_instance_valid(u.muzzle_node) and u.muzzle_node.is_inside_tree():
		return u.muzzle_node.global_position
	var gun: float = 0.45
	if u.weapon != "":
		var w: Dictionary = WEAPONS[u.weapon]
		gun = w["gun"]
	return u.node.to_global(Vector3(0.25, 0.9, -(gun + 0.15)))


## Láser de puntería: solo hacia enemigos que se pueden disparar. Su color indica la
## cobertura del objetivo (rojo = expuesto, naranja = media, azul = total).
func _update_laser() -> void:
	_update_cursor()
	laser.visible = false
	laser_dot.visible = false
	laser_label.visible = false
	if selected == null or not _can_act() or selected.ap <= 0 or not in_bounds(hover):
		return
	if wheel_open or action_mode == "move":
		return
	if skill_mode and not (selected.skill == "certero" or selected.skill == "rafaga"):
		return
	var t := unit_at(hover)
	if t == null or t.team != 1:
		return
	laser_label.visible = true
	laser_label.position = t.node.position + Vector3(0, 3.0, 0)
	if not can_shoot(selected, t):
		laser_label.text = "SIN TIRO"
		laser_label.modulate = Color(0.7, 0.7, 0.7)
		return
	var bonus := 0
	if skill_mode and selected.skill == "certero":
		bonus = 40
	elif skill_mode and selected.skill == "rafaga":
		bonus = -20
	var lvl := cover_level(selected, t)
	var col: Color = COVER_COLORS[lvl]
	_face(selected, t.pos)
	var a := _muzzle(selected)
	var b := t.node.position + Vector3(0, 0.9, 0)
	var dist := a.distance_to(b)
	var bm := laser.mesh as BoxMesh
	bm.size = Vector3(0.04, 0.04, dist)
	laser.position = (a + b) / 2.0
	laser.look_at(b, Vector3.UP)
	(laser.material_override as StandardMaterial3D).albedo_color = Color(col.r, col.g, col.b, 0.9)
	laser.visible = true
	laser_dot.position = b
	(laser_dot.material_override as StandardMaterial3D).albedo_color = col
	laser_dot.visible = true
	laser_label.text = "%s · %d%%" % [COVER_NAMES[lvl], hit_chance(selected, t, bonus)]
	laser_label.modulate = col


# ---------- Marcadores vectoriales: marca de selección, alcance y objetivos ----------
# En vez de pintar casillas, el alcance se dibuja como un contorno suave (el borde real de lo que se puede
# alcanzar, con las esquinas redondeadas) y los objetivos como círculos. La unidad elegida lleva un anillo verde.

func _flat_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _make_ring(radius: float, band: float, color: Color) -> MeshInstance3D:
	var tm := TorusMesh.new()
	tm.outer_radius = radius
	tm.inner_radius = radius - band
	tm.rings = 48
	tm.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = tm
	mi.material_override = _flat_material(color)
	mi.scale = Vector3(1.0, 0.18, 1.0)  # aplanado: un aro sobre el suelo
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _make_disc(radius: float, color: Color) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.01
	cm.radial_segments = 40
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = _flat_material(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Círculo sobre una casilla (aro + relleno suave). Se usa para enemigos, aliados y destinos.
func _add_ring(pos: Vector2i, color: Color, radius: float = 0.46, filled: bool = true) -> void:
	var base := _tile_to_world(pos)
	var r := _make_ring(radius, 0.07, Color(color.r, color.g, color.b, 0.95))
	r.position = base + Vector3(0, 0.05, 0)
	markers.add_child(r)
	if filled:
		var d := _make_disc(radius - 0.04, Color(color.r, color.g, color.b, 0.20))
		d.position = base + Vector3(0, 0.035, 0)
		markers.add_child(d)


## Vista previa de la explosión de una granada: círculo de 1.5 casillas de radio (zona de 3×3).
func _add_blast(center: Vector2i) -> void:
	var base := _tile_to_world(center)
	var d := _make_disc(1.5, Color(1.0, 0.50, 0.10, 0.26))
	d.position = base + Vector3(0, 0.035, 0)
	markers.add_child(d)
	var r := _make_ring(1.5, 0.08, Color(1.0, 0.60, 0.20, 0.95))
	r.position = base + Vector3(0, 0.05, 0)
	markers.add_child(r)


func _loop_area(lp: PackedVector2Array) -> float:
	var a := 0.0
	for i in lp.size():
		var p := lp[i]
		var q := lp[(i + 1) % lp.size()]
		a += p.x * q.y - q.x * p.y
	return a / 2.0


## Bordes de un conjunto de casillas encadenados en contornos cerrados (en coordenadas de esquina).
func _region_loops(tiles: Dictionary) -> Array:
	var edges := {}  # esquina de salida -> lista de esquinas de llegada
	var total := 0
	for t in tiles:
		var x: int = t.x
		var y: int = t.y
		var sides := [[Vector2i.UP, Vector2i(x, y), Vector2i(x + 1, y)],
			[Vector2i.RIGHT, Vector2i(x + 1, y), Vector2i(x + 1, y + 1)],
			[Vector2i.DOWN, Vector2i(x + 1, y + 1), Vector2i(x, y + 1)],
			[Vector2i.LEFT, Vector2i(x, y + 1), Vector2i(x, y)]]
		for s in sides:
			if not tiles.has(t + s[0]):  # lado sin vecina: es parte del borde (sentido horario)
				if not edges.has(s[1]):
					edges[s[1]] = []
				edges[s[1]].append(s[2])
				total += 1
	var loops: Array = []
	var guard := total + 4
	while not edges.is_empty() and guard > 0:
		var start: Vector2i = edges.keys()[0]
		var cur := start
		var din := Vector2i.ZERO
		var lp := PackedVector2Array()
		while guard > 0:
			guard -= 1
			var ends: Array = edges.get(cur, [])
			if ends.is_empty():
				break
			var nxt: Vector2i = ends[0]
			if ends.size() > 1 and din != Vector2i.ZERO:
				# En un vértice compartido por dos casillas en diagonal se gira a la derecha, para que
				# cada región siga su propio contorno.
				var best := -99
				for e in ends:
					var dd: Vector2i = e - cur
					var cr := din.x * dd.y - din.y * dd.x
					if cr > best:
						best = cr
						nxt = e
			ends.erase(nxt)
			if ends.is_empty():
				edges.erase(cur)
			lp.append(Vector2(cur))
			din = nxt - cur
			cur = nxt
			if cur == start:
				break
		if lp.size() >= 3:
			loops.append(lp)
	return loops


func _simplify_loop(lp: PackedVector2Array) -> PackedVector2Array:
	var n := lp.size()
	var out := PackedVector2Array()
	for i in n:
		var a := lp[(i - 1 + n) % n]
		var b := lp[i]
		var c := lp[(i + 1) % n]
		if absf((b - a).normalized().cross((c - b).normalized())) > 0.001:
			out.append(b)  # solo se conservan las esquinas reales
	return out


## Corte de esquinas de Chaikin: redondea el contorno.
func _chaikin(pts: PackedVector2Array, iters: int) -> PackedVector2Array:
	var cur := pts
	for it in iters:
		var nxt := PackedVector2Array()
		for i in cur.size():
			var a := cur[i]
			var b := cur[(i + 1) % cur.size()]
			nxt.append(a.lerp(b, 0.25))
			nxt.append(a.lerp(b, 0.75))
		cur = nxt
	return cur


func _avg_normal(prev: Vector2, cur: Vector2, next: Vector2) -> Vector2:
	var d1 := (cur - prev).normalized()
	var d2 := (next - cur).normalized()
	var n := Vector2(-d1.y, d1.x) + Vector2(-d2.y, d2.x)
	if n.length() < 0.001:
		n = Vector2(-d1.y, d1.x)
	return n.normalized()


## Cinta de ancho 'width' siguiendo un contorno cerrado, a la altura y.
func _ribbon_mesh(pts: PackedVector2Array, width: float, y: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	var hw := width / 2.0
	for i in n:
		var p0 := pts[i]
		var p1 := pts[(i + 1) % n]
		var n0 := _avg_normal(pts[(i - 1 + n) % n], p0, p1) * hw
		var n1 := _avg_normal(p0, p1, pts[(i + 2) % n]) * hw
		var a := Vector3(p0.x + n0.x - W / 2.0, y, p0.y + n0.y - H / 2.0)
		var b := Vector3(p0.x - n0.x - W / 2.0, y, p0.y - n0.y - H / 2.0)
		var c := Vector3(p1.x + n1.x - W / 2.0, y, p1.y + n1.y - H / 2.0)
		var d := Vector3(p1.x - n1.x - W / 2.0, y, p1.y - n1.y - H / 2.0)
		for v in [a, b, c, b, d, c]:
			st.add_vertex(v)
	return st.commit()


func _fill_mesh(pts: PackedVector2Array, y: float) -> ArrayMesh:
	var idx := Geometry2D.triangulate_polygon(pts)
	if idx.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in idx:
		st.add_vertex(Vector3(pts[i].x - W / 2.0, y, pts[i].y - H / 2.0))
	return st.commit()


## Dibuja el alcance como contorno suave + relleno tenue. Si no cambió, no se reconstruye.
func _set_region(tiles: Dictionary, color: Color) -> void:
	var h := 0
	for t in tiles:
		h += hash(t)
	var key := "%d_%d_%s" % [tiles.size(), h, color.to_html()]
	if key == region_key:
		return
	region_key = key
	for c in region_root.get_children():
		c.queue_free()
	if tiles.is_empty():
		return
	var loops := _region_loops(tiles)
	var outer_sign := 0.0
	var biggest := 0.0
	for lp in loops:
		var a := _loop_area(lp)
		if absf(a) > biggest:
			biggest = absf(a)
			outer_sign = signf(a)
	for lp in loops:
		var pts := _chaikin(_simplify_loop(lp), 3)
		if pts.size() < 3:
			continue
		var rib := MeshInstance3D.new()
		rib.mesh = _ribbon_mesh(pts, 0.07, 0.04)
		rib.material_override = _flat_material(Color(color.r, color.g, color.b, 0.95))
		rib.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		region_root.add_child(rib)
		if signf(_loop_area(lp)) == outer_sign:  # el relleno solo va dentro de los contornos exteriores
			var fm := _fill_mesh(pts, 0.03)
			if fm != null:
				var fill := MeshInstance3D.new()
				fill.mesh = fm
				fill.material_override = _flat_material(Color(color.r, color.g, color.b, 0.15))
				fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				region_root.add_child(fill)


func _refresh_markers() -> void:
	if markers == null or region_root == null or sel_ring == null:
		return
	for c in markers.get_children():
		c.queue_free()
	var region := {}
	var region_color := Color(0.35, 0.65, 1.0)
	var u := selected
	if u == null or u.node == null:
		sel_ring.visible = false
	else:
		sel_ring.visible = true
		var ring_color := Color(0.25, 1.0, 0.45) if u.ap > 0 else Color(0.45, 0.70, 0.55)
		(sel_ring.material_override as StandardMaterial3D).albedo_color = ring_color
		if _can_act() and u.ap > 0 and not skill_mode:
			if action_mode != "shoot":
				region = reachable(u)
				region.erase(u.pos)
			if action_mode != "move":
				for e in units:
					if e.team == 1 and can_shoot(u, e):
						_add_ring(e.pos, _target_color(u, e, 1.0))
		elif skill_mode:
			match u.skill:
				"granada":
					region_color = Color(0.45, 1.0, 0.40)
					for x in range(maxi(0, u.pos.x - GRENADE_RANGE), mini(W, u.pos.x + GRENADE_RANGE + 1)):
						for y in range(maxi(0, u.pos.y - GRENADE_RANGE), mini(H, u.pos.y + GRENADE_RANGE + 1)):
							var p := Vector2i(x, y)
							if p != u.pos and manhattan(u.pos, p) <= GRENADE_RANGE and has_los(u.pos, p) and not cover.has(p):
								region[p] = true
					if in_bounds(hover) and region.has(hover):
						_add_blast(hover)
				"certero", "rafaga":
					for e in units:
						if e.team == 1 and can_shoot(u, e):
							_add_ring(e.pos, _target_color(u, e, 1.0))
				"carrera":
					region_color = Color(0.30, 0.90, 0.90)
					region = reachable(u, DASH_RANGE)
					region.erase(u.pos)
				"botiquin":
					for a in units:
						if a.team == 0 and a.hp < a.max_hp and manhattan(u.pos, a.pos) <= HEAL_RANGE:
							_add_ring(a.pos, Color(0.30, 1.0, 0.50))
	_set_region(region, region_color)
	# Cursor: un aro fino sobre los soldados propios (se pueden elegir) y un punto en el destino de un movimiento
	if in_bounds(hover) and _can_act():
		var hu := unit_at(hover)
		if hu != null and hu.team == 0 and hu != u:
			_add_ring(hover, Color(1, 1, 1), 0.40, false)
		elif u != null and hu == null and region.has(hover) and not (skill_mode and u.skill == "granada"):
			_add_ring(hover, Color(1, 1, 1), 0.26, true)


func refresh() -> void:
	_refresh_markers()
	for u in units:
		_settle(u)
		if u.team == 0:
			u.label.text = "%s\nHP %d/%d  AP %d%s" % [u.uname, u.hp, u.max_hp, u.ap, "\n[VIGILANCIA]" if u.watch else ""]
			u.label.modulate = Color(0.6, 0.85, 1.0)
		else:
			u.label.text = "%s\nHP %d/%d%s" % [u.uname, u.hp, u.max_hp, "\n[VIGILANCIA]" if u.watch else ""]
			u.label.modulate = Color(1.0, 0.6, 0.6)
	hud_msg.text = message
	var info := ""
	if selected != null:
		info = "%s (%s · %s)  HP %d/%d  AP %d  Puntería %d  Daño %d  Alcance %d  Mov %d" % [
			selected.uname, selected.cls, selected.weapon, selected.hp, selected.max_hp, selected.ap,
			selected.aim, selected.dmg, selected.rng, selected.move_range]
		var t := unit_at(hover)
		if t != null and t.team == 1:
			if can_shoot(selected, t):
				var bonus := 0
				if skill_mode and selected.skill == "certero":
					bonus = 40
				elif skill_mode and selected.skill == "rafaga":
					bonus = -20
				info += "\nObjetivo: %s — %s — %d%% de acierto" % [t.uname, COVER_NAMES[cover_level(selected, t)], hit_chance(selected, t, bonus)]
			else:
				info += "\nObjetivo: %s — sin línea de tiro" % t.uname
		if action_mode != "":
			info += "   [Modo: %s]" % ("Mover" if action_mode == "move" else "Disparar")
	hud_info.text = info
	btn_end.disabled = not _can_act()
	_update_laser()


## Captura la tecla ESC aunque el árbol esté en pausa (el resto del juego no recibe entrada entonces).
class EscCatcher extends Node:
	signal pressed
	var active := Callable()

	func _init() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			if active.is_valid() and active.call():
				pressed.emit()
				get_viewport().set_input_as_handled()
