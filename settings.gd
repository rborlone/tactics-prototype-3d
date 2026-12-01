extends Node
## Ajustes del jugador (pantalla, gráficos, audio y juego): los guarda en user://settings.cfg y
## aplica los de pantalla y gráficos. La interfaz para cambiarlos está en options_menu.gd.

const PATH := "user://settings.cfg"

# ---- Pantalla
const MODE_NAMES: Array[String] = ["Ventana", "Pantalla completa", "Pantalla completa exclusiva"]
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3840, 2160),
]
const FPS_NAMES: Array[String] = ["30", "60", "120", "144", "Sin límite"]
const FPS_LIMITS: Array[int] = [30, 60, 120, 144, 0]

# ---- Gráficos (medido en una GPU integrada Intel Iris Xe a 720p)
const QUALITY_NAMES: Array[String] = ["Baja", "Media", "Alta", "Ultra", "Personalizada"]
const QUALITY_DESC: Array[String] = [
	"Sombras y suavizado FXAA. Para equipos modestos (~73 cuadros/s en una GPU integrada).",
	"Añade resplandor (glow). Equilibrada (~53 cuadros/s en una GPU integrada).",
	"Añade oclusión ambiental (sombras de contacto). Más bonita, ~38 cuadros/s en una GPU integrada.",
	"Sombras de alta resolución y MSAA 4x (bordes más limpios). Pensada para una tarjeta gráfica dedicada.",
	"Combinación elegida a mano en las opciones de abajo.",
]
const SHADOW_NAMES: Array[String] = ["Sin sombras", "Bajas", "Medias", "Altas"]
const SHADOW_SIZES: Array[int] = [0, 1024, 2048, 4096]
const AA_NAMES: Array[String] = ["Ninguno", "FXAA (rápido)", "MSAA 2x", "MSAA 4x", "TAA (temporal)"]
## Valores de cada nivel de calidad (Personalizada = lo que el jugador elija).
const PRESETS: Array[Dictionary] = [
	{"shadows": 1, "aa": 1, "ssao": false, "glow": false},
	{"shadows": 2, "aa": 1, "ssao": false, "glow": true},
	{"shadows": 2, "aa": 1, "ssao": true, "glow": true},
	{"shadows": 3, "aa": 3, "ssao": true, "glow": true},
]

# ---- Juego
const ANIM_SPEED_NAMES: Array[String] = ["Lenta", "Normal", "Rápida", "Muy rápida"]
const ANIM_SPEEDS: Array[float] = [0.75, 1.0, 1.6, 2.5]

var window_mode := 0
var resolution := Vector2i(1280, 720)        # tamaño de la ventana
var fs_resolution := Vector2i.ZERO            # resolución del 3D en pantalla completa (ZERO = nativa)
var vsync := true
var fps_limit := 4
var quality := 1
var shadows := 2
var aa := 1
var ssao := false
var glow := true
var blood := true
var music_volume := 0.6
var sfx_volume := 0.8
var anim_speed := 1
var show_grid := false
var cam_speed := 1.0
var edge_scroll := true


func load_cfg() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		set_quality(quality)
		return
	window_mode = clampi(int(cfg.get_value("pantalla", "modo", 0)), 0, MODE_NAMES.size() - 1)
	var r: Variant = cfg.get_value("pantalla", "resolucion", resolution)
	if r is Vector2i:
		resolution = r
	var fr: Variant = cfg.get_value("pantalla", "resolucion_completa", fs_resolution)
	if fr is Vector2i:
		fs_resolution = fr
	vsync = bool(cfg.get_value("pantalla", "vsync", true))
	fps_limit = clampi(int(cfg.get_value("pantalla", "fps", 4)), 0, FPS_LIMITS.size() - 1)
	set_quality(clampi(int(cfg.get_value("graficos", "calidad", 1)), 0, QUALITY_NAMES.size() - 1))
	if quality == QUALITY_NAMES.size() - 1:  # personalizada
		shadows = clampi(int(cfg.get_value("graficos", "sombras", shadows)), 0, SHADOW_NAMES.size() - 1)
		aa = clampi(int(cfg.get_value("graficos", "suavizado", aa)), 0, AA_NAMES.size() - 1)
		ssao = bool(cfg.get_value("graficos", "oclusion", ssao))
		glow = bool(cfg.get_value("graficos", "resplandor", glow))
	blood = bool(cfg.get_value("graficos", "sangre", true))
	music_volume = clampf(float(cfg.get_value("audio", "musica", 0.6)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "efectos", 0.8)), 0.0, 1.0)
	anim_speed = clampi(int(cfg.get_value("juego", "velocidad_anim", 1)), 0, ANIM_SPEEDS.size() - 1)
	show_grid = bool(cfg.get_value("juego", "rejilla", false))
	cam_speed = clampf(float(cfg.get_value("juego", "camara", 1.0)), 0.5, 2.0)
	edge_scroll = bool(cfg.get_value("juego", "bordes", true))


func save_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("pantalla", "modo", window_mode)
	cfg.set_value("pantalla", "resolucion", resolution)
	cfg.set_value("pantalla", "resolucion_completa", fs_resolution)
	cfg.set_value("pantalla", "vsync", vsync)
	cfg.set_value("pantalla", "fps", fps_limit)
	cfg.set_value("graficos", "calidad", quality)
	cfg.set_value("graficos", "sombras", shadows)
	cfg.set_value("graficos", "suavizado", aa)
	cfg.set_value("graficos", "oclusion", ssao)
	cfg.set_value("graficos", "resplandor", glow)
	cfg.set_value("graficos", "sangre", blood)
	cfg.set_value("audio", "musica", music_volume)
	cfg.set_value("audio", "efectos", sfx_volume)
	cfg.set_value("juego", "velocidad_anim", anim_speed)
	cfg.set_value("juego", "rejilla", show_grid)
	cfg.set_value("juego", "camara", cam_speed)
	cfg.set_value("juego", "bordes", edge_scroll)
	cfg.save(PATH)


## Elige un nivel de calidad; los niveles fijos rellenan las opciones sueltas.
func set_quality(i: int) -> void:
	quality = i
	if i < PRESETS.size():
		var p: Dictionary = PRESETS[i]
		shadows = p["shadows"]
		aa = p["aa"]
		ssao = p["ssao"]
		glow = p["glow"]


## Tras cambiar una opción suelta: si coincide con un nivel fijo se marca ese; si no, Personalizada.
func detect_quality() -> void:
	for i in PRESETS.size():
		var p: Dictionary = PRESETS[i]
		if p["shadows"] == shadows and p["aa"] == aa and p["ssao"] == ssao and p["glow"] == glow:
			quality = i
			return
	quality = QUALITY_NAMES.size() - 1


## Resolución que se edita en el modo actual (ventana o pantalla completa).
func current_resolution() -> Vector2i:
	if window_mode == 0:
		return resolution
	return DisplayServer.screen_get_size() if fs_resolution == Vector2i.ZERO else fs_resolution


func set_current_resolution(r: Vector2i) -> void:
	if window_mode == 0:
		resolution = r
	else:
		fs_resolution = Vector2i.ZERO if r == DisplayServer.screen_get_size() else r


## Resoluciones que caben en la pantalla, más la nativa.
func resolutions() -> Array[Vector2i]:
	var screen := DisplayServer.screen_get_size()
	var out: Array[Vector2i] = []
	for r in RESOLUTIONS:
		if r.x <= screen.x and r.y <= screen.y:
			out.append(r)
	if not out.has(screen):
		out.append(screen)
	return out


## Aplica modo de ventana, resolución, sincronización vertical y límite de cuadros.
## En pantalla completa la ventana ocupa el monitor y la resolución elegida pasa a ser la del
## 3D (con FSR si es menor que la nativa): rinde igual que bajar la resolución, pero la
## interfaz se mantiene nítida.
func apply_display() -> void:
	var vp := get_viewport()
	var screen := DisplayServer.screen_get_size()
	match window_mode:
		0:
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var usable := DisplayServer.screen_get_usable_rect()
			var size := Vector2i(mini(resolution.x, usable.size.x), mini(resolution.y, usable.size.y))
			DisplayServer.window_set_size(size)
			DisplayServer.window_set_position(usable.position + (usable.size - size) / 2)
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	var scale := 1.0
	if window_mode > 0 and screen.y > 0:
		scale = clampf(float(current_resolution().y) / float(screen.y), 0.25, 1.0)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = FPS_LIMITS[fps_limit]


## Aplica sombras, suavizado, oclusión ambiental y resplandor.
func apply_graphics(env: Environment, sun: DirectionalLight3D) -> void:
	var vp := get_viewport()
	if env != null:
		env.glow_enabled = glow
		env.ssao_enabled = ssao
	if sun != null:
		sun.shadow_enabled = shadows > 0
	if shadows > 0:
		RenderingServer.directional_shadow_atlas_set_size(SHADOW_SIZES[shadows], true)
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X,
		Viewport.MSAA_DISABLED][aa]
	vp.use_taa = aa == 4
