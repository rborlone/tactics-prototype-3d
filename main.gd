extends Node3D
## Prototipo táctico por turnos en 3D (inspirado en XCOM / Gears Tactics).
## Antes de cada misión eliges tu escuadra (3 soldados, clases repetibles).
## Clic izq.: seleccionar / mover / disparar | 1: habilidad de clase | 2: Vigilancia
## ESPACIO: fin de turno | ESC / clic der.: cancelar | R: volver al menú
## Cámara: Q/E rotar | rueda del ratón zoom | flechas mover

const W := 14
const H := 9
const MAX_AP := 2
const SQUAD_SIZE := 3
const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
const COVER_PENALTY: Array[int] = [0, 25, 45]  # ninguna, media, total
const COVER_NAMES: Array[String] = ["EXPUESTO", "COBERTURA MEDIA", "COBERTURA TOTAL"]
const COVER_COLORS: Array[Color] = [Color(1.0, 0.15, 0.15), Color(1.0, 0.65, 0.15), Color(0.35, 0.7, 1.0)]
const CLASS_ORDER: Array[String] = ["Soldado", "Francotirador", "Pesado", "Explorador", "Apoyo"]
const PLAYER_SPAWNS: Array[Vector2i] = [Vector2i(1, 2), Vector2i(1, 4), Vector2i(1, 6)]
const ENEMY_SPAWNS: Array[Vector2i] = [Vector2i(12, 2), Vector2i(12, 5), Vector2i(11, 7), Vector2i(12, 8)]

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

const COVER_X_MIN := 3  # los obstáculos aleatorios solo aparecen entre estas columnas,
const COVER_X_MAX := 10  # para no tapar las zonas de despliegue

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
# Calidad gráfica (medido en una GPU integrada Intel Iris Xe a 720p; cada nivel suma un efecto)
const QUALITY_NAMES: Array[String] = ["Baja", "Media", "Alta", "Ultra"]
const QUALITY_DESC: Array[String] = [
	"Sombras y suavizado FXAA. Para equipos modestos (~73 cuadros/s en una GPU integrada).",
	"Añade resplandor (glow). Equilibrada (~53 cuadros/s en una GPU integrada).",
	"Añade oclusión ambiental (sombras de contacto). Más bonita, ~38 cuadros/s en una GPU integrada.",
	"Añade MSAA 2x (bordes más limpios). Pensada para una tarjeta gráfica dedicada.",
]
const SETTINGS_PATH := "user://settings.cfg"
const FLOOR_VARIANTS := 4  # texturas del suelo: assets/textures/floor_0.png ... floor_3.png
const LOOPING_ANIMS: Array[String] = ["idle", "run"]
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
var quality_choice := 1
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
var markers: Node3D
var hud_layer: CanvasLayer
var hud_msg: Label
var hud_info: Label
var btn_end: Button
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
	_load_settings()
	_build_environment()
	_apply_quality()
	_build_board()
	_build_hud()
	_build_menu()
	_build_camera()
	_build_laser()
	_build_wheel()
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
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-35, 140, 0)
	fill.light_color = Color(0.55, 0.65, 0.90) if real else Color(0.45, 0.60, 1.0)
	fill.light_energy = 0.18 if real else 0.40
	add_child(fill)


## Aplica el nivel de calidad: cada nivel suma un efecto (ver QUALITY_NAMES).
func _apply_quality() -> void:
	if world_env == null:
		return
	var env := world_env.environment
	env.glow_enabled = quality_choice >= 1
	env.ssao_enabled = quality_choice >= 2
	var vp := get_viewport()
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	vp.msaa_3d = Viewport.MSAA_2X if quality_choice >= 3 else Viewport.MSAA_DISABLED


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		quality_choice = clampi(int(cfg.get_value("graficos", "calidad", 1)), 0, QUALITY_NAMES.size() - 1)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graficos", "calidad", quality_choice)
	cfg.save(SETTINGS_PATH)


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
	cover_root = Node3D.new()
	add_child(cover_root)
	markers = Node3D.new()
	add_child(markers)
	if _realistic_assets_available():
		_build_realistic_ground()
		_scatter_decor()
	else:
		_build_board_tiles()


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


func _build_realistic_ground() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7  # el terreno siempre es el mismo
	var sand := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(90, 90)
	sand.mesh = plane
	sand.material_override = _pbr_material("aerial_sand", 3.0)
	sand.position.y = -0.01
	add_child(sand)
	# Losas de concreto de una instalación abandonada, alineadas a la grilla
	for i in 2:
		var w := rng.randi_range(3, 6)
		var h := rng.randi_range(2, 3)
		var x0 := rng.randi_range(0, W - w)
		var y0 := rng.randi_range(0, H - h)
		var slab := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, 0.02, h)
		slab.mesh = bm
		var slab_mat := _pbr_material("concrete_floor_01", 2.0)
		slab_mat.albedo_color = Color(0.62, 0.58, 0.55)
		slab.material_override = slab_mat
		slab.position = _tile_to_world(Vector2i(x0, y0)) + Vector3((w - 1) / 2.0, 0.01 + i * 0.0004, (h - 1) / 2.0)
		add_child(slab)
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
	add_child(gm)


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


## Acantilados, rocas e instalaciones abandonadas alrededor del tablero (fuera de la zona de juego).
func _scatter_decor() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var decor := Node3D.new()
	add_child(decor)
	var cliffs := [[Vector3(-4.5, -0.1, -9.0), 11.0, 0.0], [Vector3(6.0, -0.1, -9.5), 13.0, 180.0],
		[Vector3(-13.0, -0.1, -1.0), 10.0, 90.0]]
	for spec in cliffs:
		var c := _load_prop("namaqualand_cliff_01", -1.0, spec[1])
		if c != null:
			c.position = spec[0]
			c.rotation_degrees.y = spec[2]
			decor.add_child(c)
	# Rocas repartidas en el borde (nunca dentro del tablero ni de su margen)
	var rocks := ["namaqualand_boulder_02", "boulder_01", "namaqualand_boulders_01", "namaqualand_boulders_01"]
	var tries := 0
	var placed := 0
	while placed < 8 and tries < 200:
		tries += 1
		var pos := Vector3(rng.randf_range(-12.0, 12.0), 0.0, rng.randf_range(-8.5, 8.0))
		if absf(pos.x) < 8.2 and pos.z > -5.8 and pos.z < 5.6:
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
	# Restos industriales del puesto abandonado
	var junk := [["old_military_compressor", Vector3(-9.8, 0, 4.2), 1.5, 40.0], ["barrel_03", Vector3(9.6, 0, -4.6), 0.9, 0.0],
		["barrel_03", Vector3(10.2, 0, -3.9), 0.9, 30.0], ["barrel_03", Vector3(9.3, 0, -3.7), 0.9, 80.0],
		["metal_jerrycan", Vector3(9.9, 0, -5.4), 0.45, 20.0], ["old_military_crate", Vector3(-9.0, 0, -3.4), -1.0, 15.0]]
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
				add_child(_box(Vector3(0.96, 0.2, 0.96), base + Vector3(0, -0.1, 0), Color(shade, shade + 0.03, shade)))
				continue
			# Variante de textura al azar (la placa lisa es la más común) y giro de 90°.
			var r := rng.randf()
			var variant := 0 if r < 0.55 else (1 if r < 0.65 else (2 if r < 0.85 else 3))
			var tile := _box(Vector3(0.96, 0.2, 0.96), base + Vector3(0, -0.1, 0), Color.WHITE)
			tile.material_override = mats[variant][1 if dark else 0]
			tile.rotation_degrees.y = rng.randi_range(0, 3) * 90.0
			add_child(tile)
	# Piso oscuro bajo el tablero: evita el vacío negro alrededor y deja ver las juntas.
	add_child(_box(Vector3(40, 0.1, 40), Vector3(0, -0.26, 0), Color(0.045, 0.05, 0.06)))


## Mapa clásico fijo (densidad 0).
func _classic_cover() -> void:
	for p in [Vector2i(4, 2), Vector2i(4, 3), Vector2i(7, 5), Vector2i(7, 6), Vector2i(9, 1), Vector2i(10, 7)]:
		cover[p] = 2
	for p in [Vector2i(3, 6), Vector2i(5, 5), Vector2i(6, 2), Vector2i(8, 3), Vector2i(8, 4), Vector2i(10, 4), Vector2i(11, 2)]:
		cover[p] = 1


## Genera los obstáculos de la misión. Reintenta hasta que todas las casillas libres
## queden conectadas (sin bolsillos cerrados ni unidades bloqueadas).
func _generate_cover(density: int) -> void:
	cover.clear()
	if density <= 0:
		_classic_cover()
		return
	var counts: Array = DENSITY_COUNTS[density]
	var full_n: int = counts[0]
	var half_n: int = counts[1]
	var cells: Array[Vector2i] = []
	for x in range(COVER_X_MIN, COVER_X_MAX + 1):
		for y in H:
			cells.append(Vector2i(x, y))
	for attempt in 60:
		cover.clear()
		cells.shuffle()
		for i in full_n + half_n:
			cover[cells[i]] = 2 if i < full_n else 1
		if _is_connected():
			return
	# Si no hubo suerte tras 60 intentos, usa el mapa clásico (que siempre es válido).
	cover.clear()
	_classic_cover()


func _is_connected() -> bool:
	var seen := {PLAYER_SPAWNS[0]: true}
	var queue: Array[Vector2i] = [PLAYER_SPAWNS[0]]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in DIRS:
			var n: Vector2i = cur + d
			if seen.has(n) or not in_bounds(n) or cover.has(n):
				continue
			seen[n] = true
			queue.append(n)
	return seen.size() == W * H - cover.size()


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
	u.anim.play(anim_name, blend)
	if anim_name == "shoot" and u.anim.has_animation("idle"):
		u.anim.queue("idle")


func _muzzle_flash(u: Unit) -> void:
	var flash := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	flash.mesh = sm
	flash.material_override = _glow_mat(Color(1.0, 0.8, 0.3), 0.85)
	flash.position = _muzzle(u)
	add_child(flash)
	var tw := create_tween()
	tw.tween_property(flash, "scale", Vector3(0.2, 0.2, 0.2), 0.09)
	tw.tween_callback(flash.queue_free)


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
	n.rotation_degrees.y = -90.0 if u.team == 0 else 90.0
	add_child(n)
	u.node = n
	u.label = lb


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
		else:
			mount.add_child(_box(Vector3(0.07, 0.5, 0.1), Vector3(0, 0.25, 0), Color(0.12, 0.12, 0.14)))
	var ap := _find_node_of_type(model, "AnimationPlayer") as AnimationPlayer
	if ap == null:
		return
	u.anim = ap
	for an in LOOPING_ANIMS:
		if ap.has_animation(an):
			ap.get_animation(an).loop_mode = Animation.LOOP_LINEAR
	if ap.has_animation("idle"):
		ap.play("idle")
		ap.seek(randf() * ap.current_animation_length, true)  # que no respiren todos a la vez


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


func _make_button(text: String, w: float = 200.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 40)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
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
	help.text = "Clic der. / Tab: rueda de acciones | Clic: seleccionar/mover/disparar | 1: habilidad | 2: vigilancia | ESC: cancelar | Q/E: rotar | Rueda: zoom | F11: pantalla completa | R: menú"
	help.add_theme_font_size_override("font_size", 13)
	help.add_theme_color_override("font_color", Color(0.88, 0.88, 0.88))
	help.add_theme_constant_override("outline_size", 5)
	help.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	bottom.add_child(help)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 12)


func _build_menu() -> void:
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 10
	add_child(menu_layer)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.88)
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
	title.text = "ELIGE TU ESCUADRA"
	title.add_theme_font_size_override("font_size", 34)
	vb.add_child(title)
	var sub := Label.new()
	sub.text = "Elige la clase y el arma de cada uno de tus %d soldados (puedes repetir)." % SQUAD_SIZE
	sub.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	vb.add_child(sub)
	for i in SQUAD_SIZE:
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
		desc.add_theme_font_size_override("font_size", 15)
		row.add_child(desc)
		menu_descs.append(desc)
		_update_menu_desc(i)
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
	for dn in DENSITY_NAMES:
		db.add_item(dn)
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
	var q_row := HBoxContainer.new()
	q_row.add_theme_constant_override("separation", 14)
	vb.add_child(q_row)
	var q_lbl := Label.new()
	q_lbl.text = "Calidad gráfica:"
	q_lbl.add_theme_font_size_override("font_size", 18)
	q_row.add_child(q_lbl)
	var qb := OptionButton.new()
	qb.custom_minimum_size = Vector2(190, 44)
	qb.add_theme_font_size_override("font_size", 18)
	for qn in QUALITY_NAMES:
		qb.add_item(qn)
	qb.selected = quality_choice
	q_row.add_child(qb)
	var q_desc := Label.new()
	q_desc.custom_minimum_size = Vector2(700, 0)
	q_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	q_desc.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	q_desc.text = QUALITY_DESC[quality_choice]
	q_row.add_child(q_desc)
	qb.item_selected.connect(func(idx: int) -> void:
		quality_choice = idx
		q_desc.text = QUALITY_DESC[idx]
		_apply_quality()
		_save_settings())
	var start := _make_button("COMENZAR MISIÓN", 260)
	start.add_theme_font_size_override("font_size", 22)
	start.custom_minimum_size = Vector2(260, 56)
	start.pressed.connect(_start_mission)
	vb.add_child(start)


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


func _build_camera() -> void:
	pivot = Node3D.new()
	add_child(pivot)
	cam = Camera3D.new()
	cam.fov = 45
	pivot.add_child(cam)
	_update_camera()


func _update_camera() -> void:
	cam.position = Vector3(0, cam_dist * 0.75, cam_dist * 0.65)
	cam.look_at(pivot.global_position)


func _process(delta: float) -> void:
	var yaw := 0.0
	if Input.is_key_pressed(KEY_Q):
		yaw += 1.0
	if Input.is_key_pressed(KEY_E):
		yaw -= 1.0
	pivot.rotation_degrees.y += yaw * 90.0 * delta
	var dir := Vector3(Input.get_axis("ui_left", "ui_right"), 0, Input.get_axis("ui_up", "ui_down"))
	if dir != Vector3.ZERO:
		pivot.position += pivot.basis * dir * 8.0 * delta
		pivot.position.x = clampf(pivot.position.x, -W / 2.0, W / 2.0)
		pivot.position.z = clampf(pivot.position.z, -H / 2.0, H / 2.0)


# ---------- Menú y arranque de misión ----------

func _show_menu() -> void:
	for u in units:
		u.node.queue_free()
	units.clear()
	selected = null
	skill_mode = false
	action_mode = ""
	_close_wheel()
	in_menu = true
	menu_layer.visible = true
	hud_layer.visible = false
	for c in markers.get_children():
		c.queue_free()
	_update_laser()


func _start_mission() -> void:
	units.clear()
	_generate_cover(density_choice)
	_rebuild_cover_meshes()
	var counts := {}
	for i in SQUAD_SIZE:
		var cn: String = CLASS_ORDER[squad_choice[i]]
		counts[cn] = counts.get(cn, 0) + 1
		var c: Dictionary = CLS[cn]
		var nm: String = c["base"] if counts[cn] == 1 else "%s %d" % [c["base"], counts[cn]]
		units.append(_make_unit(cn, WEAPON_ORDER[weapon_choice[i]], PLAYER_SPAWNS[i], nm))
	var diff: Dictionary = DIFFICULTY[difficulty_choice]
	ai_level = diff["ai"]
	var roster: Array[Dictionary] = []
	if stage.has("enemies"):
		roster.assign(stage["enemies"])
	else:
		roster = _random_enemy_roster(diff["count"])
	var letters := ["A", "B", "C", "D", "E"]
	for i in mini(roster.size(), ENEMY_SPAWNS.size()):
		var r: Dictionary = roster[i]
		units.append(_make_unit(r["cls"], r["weapon"], ENEMY_SPAWNS[i], "%s %s" % [r["cls"], letters[i]], 1, diff["hp"]))
	for u in units:
		_spawn_node(u)
	selected = null
	skill_mode = false
	action_mode = ""
	player_turn = true
	busy = false
	game_over = false
	in_menu = false
	message = "Tu turno. Selecciona una unidad."
	if stage.has("intro"):
		message = "%s  %s" % [stage["intro"], message]
	menu_layer.visible = false
	hud_layer.visible = true
	refresh()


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
	_play(u, "run")
	for p in path:
		_face(u, p)
		var tw := create_tween()
		tw.tween_property(u.node, "position", _tile_to_world(p), 0.15)
		await tw.finished
		u.pos = p
		# Vigilancia: quien esté en guardia dispara al rival que se mueve a su vista
		# (vale para los dos bandos).
		for w in units.filter(func(x: Unit) -> bool: return x.team != u.team and x.watch):
			if units.has(u) and units.has(w) and can_shoot(w, u):
				w.watch = false
				message = "¡%s dispara en vigilancia!" % w.uname
				refresh()
				await _shot(w, u, -10, 0)
				_check_end()
		if not units.has(u):
			return
	_play(u, "idle")
	refresh()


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
	var to := tgt.node.position + Vector3(0, 0.9, 0)
	if not hit:
		to += Vector3(randf_range(-0.8, 0.8), randf_range(-0.3, 0.5), randf_range(-0.8, 0.8))
	# Retroceso del arma, fogonazo en la boca del cañón y proyectil desde ahí.
	_play(att, "shoot", 0.05)
	if att.anim != null:
		await get_tree().create_timer(0.08).timeout
	if not units.has(att):
		return 0  # murió en vigilancia mientras apuntaba
	_muzzle_flash(att)
	await _fly(_muzzle(att), to, 0.08, Color(1.0, 0.85, 0.25), 0.25)
	if not hit:
		message = "%s falla a %s (%d%%)." % [att.uname, tgt.uname, chance]
		_float_text(tgt.node.position + Vector3(0, 2.3, 0), "FALLO", Color.WHITE)
		return 0
	tgt.hp -= dmg
	message = "%s acierta a %s (%d%%): -%d HP." % [att.uname, tgt.uname, chance, dmg]
	_float_text(tgt.node.position + Vector3(0, 2.3, 0), "-%d" % dmg, Color(1, 0.3, 0.3))
	var punch := create_tween()
	punch.tween_property(tgt.node, "scale", Vector3(1.2, 1.2, 1.2), 0.07)
	punch.tween_property(tgt.node, "scale", Vector3.ONE, 0.1)
	await punch.finished
	if tgt.hp <= 0:
		await _kill(tgt)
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
	if killed:
		_refund_kill(att, tgt)
	refresh()
	_check_end()


func do_grenade(att: Unit, tile: Vector2i) -> void:
	att.ap -= 1
	_face(att, tile)
	var center := _tile_to_world(tile)
	await _fly(att.node.position + Vector3(0, 1.0, 0), center + Vector3(0, 0.3, 0), 0.12, Color(0.4, 1.0, 0.4), 0.4)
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
		v.hp -= 3
		names.append(v.uname)
		_float_text(v.node.position + Vector3(0, 2.3, 0), "-3", Color(1, 0.5, 0.2))
	for v: Unit in victims:
		if v.hp <= 0:
			await _kill(v)
	message = "%s lanza una granada: %s." % [att.uname, ", ".join(names) if not names.is_empty() else "sin víctimas"]
	refresh()
	_check_end()


func do_heal(healer: Unit, ally: Unit) -> void:
	healer.ap -= 1
	var amount := mini(3, ally.max_hp - ally.hp)
	ally.hp += amount
	_face(healer, ally.pos)
	_float_text(ally.node.position + Vector3(0, 2.3, 0), "+%d" % amount, Color(0.4, 1.0, 0.5))
	message = "%s cura %d HP a %s." % [healer.uname, amount, ally.uname]
	await get_tree().create_timer(0.4).timeout
	refresh()


func _kill(u: Unit) -> void:
	units.erase(u)
	if u == selected:
		selected = null
	if u.anim != null and u.anim.has_animation("die"):
		# Cae con la animación, se queda un momento en el suelo y se hunde sin bloquear el juego.
		u.label.visible = false
		u.anim.play("die", 0.05)
		await get_tree().create_timer(0.9).timeout
		var sink := create_tween()
		sink.tween_interval(0.6)
		sink.tween_property(u.node, "position:y", -0.6, 0.5)
		sink.tween_callback(u.node.queue_free)
		return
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
		message = "¡VICTORIA! Pulsa R para volver al menú."
	elif players.is_empty():
		game_over = true
		message = "DERROTA. Pulsa R para volver al menú."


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
	skill_mode = false
	message = "%s queda en vigilancia." % selected.uname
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
	refresh()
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
	message = "Tu turno."
	refresh()


func _enemy_act(e: Unit) -> void:
	e.ap = MAX_AP
	e.watch = false
	if e.cd > 0:
		e.cd -= 1
	while e.ap > 0 and not game_over and units.has(e):
		await get_tree().create_timer(0.4).timeout
		var act := _ai_choose(e)
		match act["type"]:
			"shoot":
				if act.has("skill"):
					e.cd = SKILLS[e.skill]["cd"]
				await do_shoot(e, act["target"], act["aim"], act["dmg"], act["cost"])
			"burst":
				e.cd = SKILLS[e.skill]["cd"]
				await do_burst(e, act["target"])
			"grenade":
				e.cd = SKILLS[e.skill]["cd"]
				await do_grenade(e, act["tile"])
			"heal":
				e.cd = SKILLS[e.skill]["cd"]
				await do_heal(e, act["target"])
			"move":
				if act["dash"]:
					e.cd = SKILLS[e.skill]["cd"]
					message = "%s corre." % e.uname
				else:
					message = "%s se reposiciona." % e.uname
				await do_move(e, act["tile"])
			"watch":
				e.ap -= 1
				e.watch = true
				message = "%s queda en vigilancia." % e.uname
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

func _mouse_tile() -> Vector2i:
	var mp := get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(mp)
	var dir := cam.project_ray_normal(mp)
	var hit = Plane(Vector3.UP, 0.5).intersects_ray(from, dir)
	if hit == null:
		return Vector2i(-1, -1)
	return Vector2i(floori(hit.x + W / 2.0), floori(hit.z + H / 2.0))


func _toggle_fullscreen() -> void:
	var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)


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
		return
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_R:
				if not busy or game_over:
					_show_menu()
			KEY_SPACE:
				if _can_act():
					end_player_turn()
			KEY_1:
				_activate_skill()
			KEY_2:
				_do_overwatch()
			KEY_TAB:
				if wheel_open:
					_close_wheel()
				else:
					_open_wheel()
			KEY_ESCAPE:
				_cancel_action()
	elif event is InputEventMouseMotion:
		var t := _mouse_tile()
		if t != hover:
			hover = t
			refresh()
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				cam_dist = maxf(8.0, cam_dist - 1.0)
				_update_camera()
			MOUSE_BUTTON_WHEEL_DOWN:
				cam_dist = minf(30.0, cam_dist + 1.0)
				_update_camera()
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
					message = "%s seleccionado (AP %d)." % [u.uname, u.ap]
				_open_wheel(selected != null and t == selected.pos)
			MOUSE_BUTTON_LEFT:
				_click(_mouse_tile())


func _click(tile: Vector2i) -> void:
	if not _can_act() or not in_bounds(tile):
		return
	if skill_mode and selected != null:
		await _use_skill_on(tile)
		return
	var clicked := unit_at(tile)
	if clicked != null and clicked.team == 0:
		selected = clicked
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
	for x in units:
		if x.team == 1 and can_shoot(u, x):
			has_target = true
			break
	var cls_color: Color = CLS[u.cls]["color"]
	out.append({"id": "shoot", "name": "Disparar", "sub": "1 AP", "color": Color(1.0, 0.35, 0.30), "icon": "shoot",
		"enabled": u.ap >= 1 and has_target, "why": "sin AP" if u.ap < 1 else "ningún enemigo a tiro",
		"desc": "Dispara a un enemigo a tiro. Al apuntar ves su cobertura y el % de acierto. Una baja devuelve 1 AP."})
	var skill_sub := "%d AP" % int(sk["ap"])
	if u.cd > 0:
		skill_sub += "  ·  CD %d" % u.cd
	out.append({"id": "skill", "name": sk["name"], "sub": skill_sub, "color": cls_color, "icon": u.skill,
		"enabled": u.cd == 0 and u.ap >= int(sk["ap"]),
		"why": ("en enfriamiento (%d turnos)" % u.cd) if u.cd > 0 else ("necesita %d AP" % int(sk["ap"])),
		"desc": sk["desc"]})
	out.append({"id": "watch", "name": "Vigilancia", "sub": "1 AP", "color": Color(0.30, 0.85, 1.0), "icon": "watch",
		"enabled": u.ap >= 1 and not u.watch, "why": "ya está en vigilancia" if u.watch else "sin AP",
		"desc": "Dispara (-10 de puntería) al primer enemigo que se mueva a la vista durante su turno."})
	out.append({"id": "move", "name": "Mover", "sub": "1 AP", "color": Color(0.35, 0.60, 1.0), "icon": "move",
		"enabled": u.ap >= 1, "why": "sin AP",
		"desc": "Mueve al soldado hasta %d casillas. Cuesta 1 AP." % u.move_range})
	return out


func _open_wheel(drag: bool = false) -> void:
	if wheel_open or not _can_act() or selected == null:
		return
	skill_mode = false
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
		_wheel_text(font, s["sub"], mid_pt + Vector2(0, 28), 12, tint.darkened(0.12))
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


func _refresh_markers() -> void:
	for c in markers.get_children():
		c.queue_free()
	if selected != null:
		_add_marker(selected.pos, Color(1, 0.9, 0.2, 0.5))
		if _can_act() and selected.ap > 0 and not skill_mode:
			if action_mode != "shoot":
				for t in reachable(selected):
					if t != selected.pos:
						_add_marker(t, Color(0.3, 0.6, 1.0, 0.35))
			if action_mode != "move":
				for u in units:
					if u.team == 1 and can_shoot(selected, u):
						_add_marker(u.pos, _target_color(selected, u, 0.5))
		elif skill_mode:
			match selected.skill:
				"granada":
					for x in W:
						for y in H:
							var p := Vector2i(x, y)
							if manhattan(selected.pos, p) <= GRENADE_RANGE and has_los(selected.pos, p) and not cover.has(p):
								_add_marker(p, Color(0.5, 1.0, 0.4, 0.22))
					if in_bounds(hover) and manhattan(selected.pos, hover) <= GRENADE_RANGE and has_los(selected.pos, hover):
						for dx in range(-1, 2):
							for dy in range(-1, 2):
								var q := hover + Vector2i(dx, dy)
								if in_bounds(q):
									_add_marker(q, Color(1.0, 0.5, 0.1, 0.45))
				"certero", "rafaga":
					for u in units:
						if u.team == 1 and can_shoot(selected, u):
							_add_marker(u.pos, _target_color(selected, u, 0.55))
				"carrera":
					for t in reachable(selected, DASH_RANGE):
						if t != selected.pos:
							_add_marker(t, Color(0.3, 0.9, 0.9, 0.3))
				"botiquin":
					for u in units:
						if u.team == 0 and u.hp < u.max_hp and manhattan(selected.pos, u.pos) <= HEAL_RANGE:
							_add_marker(u.pos, Color(0.3, 1.0, 0.5, 0.55))
	if in_bounds(hover) and not (skill_mode and selected != null and selected.skill == "granada"):
		_add_marker(hover, Color(1, 1, 1, 0.18))


func refresh() -> void:
	_refresh_markers()
	for u in units:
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
