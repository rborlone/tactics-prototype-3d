extends CanvasLayer
## Menú de opciones con pestañas: Pantalla, Gráficos, Audio y Juego. Se abre desde la pantalla
## de misiones y desde la pausa. Cada cambio se aplica y se guarda al momento.
##
## main.gd lo crea con setup(main) y lo abre con open(al_cerrar). Usa los estilos de main.gd
## (_panel_style, _pbtn, _plabel) para verse igual que el resto de la interfaz.

var main: Node
var s: Node  # settings.gd
var _on_close := Callable()
var _quality: OptionButton
var _quality_desc: Label
var _shadows: OptionButton
var _aa: OptionButton
var _ssao: CheckButton
var _glow: CheckButton
var _mode: OptionButton
var _res: OptionButton
var _res_hint: Label
var _res_list: Array[Vector2i] = []
var _first: Control


func setup(main_node: Node) -> void:
	main = main_node
	s = main.settings
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS  # funciona con el juego en pausa
	visible = false
	_build()


func open(on_close: Callable = Callable()) -> void:
	_on_close = on_close
	_refresh()
	visible = true
	_first.grab_focus.call_deferred()


func close() -> void:
	visible = false
	if _on_close.is_valid():
		_on_close.call()


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()


# ---------------------------------------------------------------- construcción

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", main._panel_style())
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(760, 0)
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	var title: Label = main._plabel("OPCIONES", 32)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(760, 380)
	tabs.add_theme_font_size_override("font_size", 17)
	vb.add_child(tabs)
	_build_display(_tab(tabs, "Pantalla"))
	_build_graphics(_tab(tabs, "Gráficos"))
	_build_audio(_tab(tabs, "Audio"))
	_build_game(_tab(tabs, "Juego"))
	var back: Button = main._pbtn("Volver", close, 200)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(back)
	_first = tabs.get_tab_bar()


func _tab(tabs: TabContainer, name: String) -> GridContainer:
	var margin := MarginContainer.new()
	margin.name = name
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	tabs.add_child(margin)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 14)
	margin.add_child(grid)
	return grid


func _label(grid: GridContainer, text: String) -> void:
	var l: Label = main._plabel(text, 17)
	l.custom_minimum_size = Vector2(260, 0)
	grid.add_child(l)


func _note(grid: GridContainer, text: String) -> Label:
	grid.add_child(Control.new())
	var l: Label = main._plabel(text, 13, Color(0.68, 0.70, 0.76))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(420, 0)
	grid.add_child(l)
	return l


func _options(grid: GridContainer, names: Array, selected: int, on_pick: Callable) -> OptionButton:
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(300, 36)
	ob.add_theme_font_size_override("font_size", 16)
	for n in names:
		ob.add_item(str(n))
	ob.selected = selected
	ob.item_selected.connect(func(i: int) -> void:
		main.audio.play("ui_click", -8.0)
		on_pick.call(i)
		s.save_cfg())
	grid.add_child(ob)
	return ob


func _check(grid: GridContainer, on: bool, on_toggle: Callable) -> CheckButton:
	var cb := CheckButton.new()
	cb.button_pressed = on
	cb.toggled.connect(func(v: bool) -> void:
		main.audio.play("ui_click", -8.0)
		on_toggle.call(v)
		s.save_cfg())
	grid.add_child(cb)
	return cb


func _slider(grid: GridContainer, lo: float, hi: float, step: float, value: float, on_change: Callable) -> HSlider:
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.value = value
	sl.custom_minimum_size = Vector2(300, 30)
	sl.value_changed.connect(func(v: float) -> void:
		on_change.call(v)
		s.save_cfg())
	grid.add_child(sl)
	return sl


func _build_display(g: GridContainer) -> void:
	_label(g, "Modo")
	_mode = _options(g, s.MODE_NAMES, s.window_mode, func(i: int) -> void:
		s.window_mode = i
		s.apply_display()
		_refresh())
	_label(g, "Resolución")
	_res = _options(g, [], 0, func(i: int) -> void:
		s.set_current_resolution(_res_list[i])
		s.apply_display())
	_res_hint = _note(g, "")
	_label(g, "Sincronización vertical (VSync)")
	_check(g, s.vsync, func(v: bool) -> void:
		s.vsync = v
		s.apply_display())
	_note(g, "Evita el desgarro de la imagen. Desactívala solo para medir el rendimiento.")
	_label(g, "Límite de cuadros por segundo")
	_options(g, s.FPS_NAMES, s.fps_limit, func(i: int) -> void:
		s.fps_limit = i
		s.apply_display())


func _build_graphics(g: GridContainer) -> void:
	_label(g, "Calidad")
	_quality = _options(g, s.QUALITY_NAMES, s.quality, func(i: int) -> void:
		if i < s.PRESETS.size():
			s.set_quality(i)
		else:
			s.quality = i
		main._apply_quality()
		_refresh())
	_quality_desc = _note(g, "")
	_label(g, "Sombras")
	_shadows = _options(g, s.SHADOW_NAMES, s.shadows, func(i: int) -> void:
		s.shadows = i
		_custom_changed())
	_label(g, "Suavizado de bordes")
	_aa = _options(g, s.AA_NAMES, s.aa, func(i: int) -> void:
		s.aa = i
		_custom_changed())
	_label(g, "Oclusión ambiental (SSAO)")
	_ssao = _check(g, s.ssao, func(v: bool) -> void:
		s.ssao = v
		_custom_changed())
	_label(g, "Resplandor (glow)")
	_glow = _check(g, s.glow, func(v: bool) -> void:
		s.glow = v
		_custom_changed())
	_label(g, "Sangre")
	_check(g, s.blood, func(v: bool) -> void: s.blood = v)


func _build_audio(g: GridContainer) -> void:
	_label(g, "Música")
	_slider(g, 0.0, 1.0, 0.05, s.music_volume, func(v: float) -> void:
		s.music_volume = v
		main.audio.music_volume = v
		main.audio.apply_volumes())
	_label(g, "Efectos")
	_slider(g, 0.0, 1.0, 0.05, s.sfx_volume, func(v: float) -> void:
		s.sfx_volume = v
		main.audio.sfx_volume = v
		main.audio.apply_volumes()
		main.audio.play("ui_click", -6.0))


func _build_game(g: GridContainer) -> void:
	_label(g, "Velocidad de las animaciones")
	_options(g, s.ANIM_SPEED_NAMES, s.anim_speed, func(i: int) -> void:
		s.anim_speed = i
		main._apply_settings())
	_label(g, "Mostrar la rejilla")
	_check(g, s.show_grid, func(v: bool) -> void:
		s.show_grid = v
		main._apply_settings())
	_label(g, "Velocidad de la cámara")
	_slider(g, 0.5, 2.0, 0.1, s.cam_speed, func(v: float) -> void: s.cam_speed = v)
	_label(g, "Mover la cámara con los bordes")
	_check(g, s.edge_scroll, func(v: bool) -> void: s.edge_scroll = v)
	_note(g, "Llevar el mouse al borde de la pantalla desplaza la cámara.")


func _custom_changed() -> void:
	s.detect_quality()
	main._apply_quality()
	_refresh()


## Pone los controles al día (tras cambiar el nivel de calidad, el modo o con F11).
func _refresh() -> void:
	_mode.selected = s.window_mode
	_res_list = s.resolutions()
	var cur: Vector2i = s.current_resolution()
	if not _res_list.has(cur):
		_res_list.append(cur)
	_res.clear()
	var native := DisplayServer.screen_get_size()
	for r in _res_list:
		_res.add_item("%d × %d%s" % [r.x, r.y, "  (nativa)" if r == native else ""])
	_res.selected = _res_list.find(cur)
	_res_hint.text = ("Tamaño de la ventana." if s.window_mode == 0 else
		"En pantalla completa es la resolución del 3D (con FSR si es menor que la nativa): bajarla "
		+ "mejora el rendimiento y la interfaz se mantiene nítida.")
	_quality.selected = s.quality
	_quality_desc.text = s.QUALITY_DESC[s.quality]
	_shadows.selected = s.shadows
	_aa.selected = s.aa
	_ssao.set_pressed_no_signal(s.ssao)
	_glow.set_pressed_no_signal(s.glow)
