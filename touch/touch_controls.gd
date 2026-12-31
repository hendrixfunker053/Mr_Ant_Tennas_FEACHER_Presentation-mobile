extends Node
## Port Android: joystick + Z X C estilo Kristal, hitbox de 4 carriles y bordes.
## Envía teclas normales, así que el juego no necesita saber que hay una pantalla táctil.

const CONFIG_PATH := "user://touch.cfg"
const GAME := Vector2(640, 480)
const BORDER := Vector2(960, 540)
const AREA := 19.675
const BACK := 45.0
const ES := preload("res://touch/es.gd")
## Segundos antes de una nota en los que el boton de controles pausa.
const NOTE_WARNING := 2.0
const FADE_TIME := 0.25
const DIRS := ["left", "down", "up", "right"]
const STICK_KEYS := {"left": KEY_LEFT, "down": KEY_DOWN, "up": KEY_UP, "right": KEY_RIGHT}
const HITBOX_RATIOS := [16.0 / 9.0, 20.0 / 9.0]
const HITBOX_NAMES := ["Medium (16:9)", "Large (20:9)"]
const BORDER_NAMES := ["None", "Wide", "Dynamic", "Simple"]
const FALLBACK_COLORS := [Color("c24b99"), Color("00c8ff"), Color("12fa05"), Color("f9393f")]
## Fragmento de la ruta de la escena -> borde. El orden importa.
const LOCATIONS := [
	["serenade-spectacular", "spectacular"], ["serenade", "serenade"], ["feacher", "feacher"],
	["gash", "gash"], ["a-song-from-the-lake", "morning"], ["credits/lake", "lake"],
	["credits_flower", "castletown"],
]
const DEFAULTS := {
	"bs": 2.5, "stick": 3.3, "type": 0, "alpha": 0.5,
	"hitbox": 0, "hit_alpha": 0.35, "color_source": 0, "border": 2,
}

var cfg: Dictionary = {}
var atlas: Texture2D
var font: Font
var borders: Dictionary = {}

var fingers: Dictionary = {}
var sent: Dictionary = {}
var gameplay := false
var editing := false
var editing_hitbox := false
var pausing := false
var joy_fade := 1.0
var stick_knob := Vector2.ZERO
var lane_glow := [0.0, 0.0, 0.0, 0.0]
var lane_colors: Array = FALLBACK_COLORS.duplicate()
var color_timer := 0.0
var color_cache: Dictionary = {}

var border_now := "menu"
var border_prev := "menu"
var border_mix := 1.0

var win := Vector2.ZERO
var attached_size := Vector2.ZERO
var vp: RID
var canvas: RID
var back_item: RID
var game_item: RID
var hit_item: RID
var joy_item: RID
var premul := CanvasItemMaterial.new()


func _ready() -> void:
	_load_config()
	_setup_translation()
	if not (OS.has_feature("mobile") or "--touch" in OS.get_cmdline_user_args()):
		set_process(false)
		set_process_input(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.emulate_mouse_from_touch = false
	Input.use_accumulated_input = false
	get_tree().quit_on_go_back = false

	atlas = load("res://touch/controls.png")
	font = load("res://touch/determination.ttf")
	font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	for id in ["simple", "menu", "feacher", "gash", "serenade", "spectacular", "lake", "castletown", "morning"]:
		borders[id] = load("res://touch/borders/%s.png" % id)
	_make_compositor()


## Un viewport del tamaño de la pantalla, sin padre, que se dibuja encima del juego 4:3.
func _make_compositor() -> void:
	premul.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	vp = RenderingServer.viewport_create()
	canvas = RenderingServer.canvas_create()
	RenderingServer.viewport_attach_canvas(vp, canvas)
	RenderingServer.viewport_set_disable_3d(vp, true)
	RenderingServer.viewport_set_update_mode(vp, RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	RenderingServer.viewport_set_active(vp, true)
	back_item = _make_item(0)
	game_item = _make_item(1)
	hit_item = _make_item(2)
	joy_item = _make_item(3)
	RenderingServer.canvas_item_set_material(game_item, premul.get_rid())


func _make_item(index: int) -> RID:
	var item := RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(item, canvas)
	RenderingServer.canvas_item_set_draw_index(item, index)
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_NEAREST)
	return item


func _exit_tree() -> void:
	if not vp.is_valid():
		return
	for rid in [back_item, game_item, hit_item, joy_item, canvas, vp]:
		RenderingServer.free_rid(rid)


func _notification(what: int) -> void:
	if not vp.is_valid():
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_all()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if editing:
			_close_editor()
		elif gameplay:
			_tap(_key("pause", KEY_BACKSPACE))
		else:
			_tap(_key("menu_cancel", KEY_ESCAPE))


# --- Configuración -----------------------------------------------------------

func _load_config() -> void:
	cfg = DEFAULTS.duplicate()
	cfg["lang"] = 1 if OS.get_locale_language() == "es" else 0
	_default_positions()
	var file := ConfigFile.new()
	if file.load(CONFIG_PATH) == OK:
		for k in file.get_section_keys("touch"):
			cfg[k] = file.get_value("touch", k)
	stick_knob = _knob_rest()


func _save_config() -> void:
	var file := ConfigFile.new()
	for k in cfg:
		file.set_value("touch", k, cfg[k])
	file.save(CONFIG_PATH)


func _default_positions() -> void:
	var size := Vector2(get_window().size)
	var side: float = _view(size).y_offset.x / _view(size).scale
	var r: float = GAME.x + side
	cfg["z"] = Vector2(r - 250, 367)
	cfg["x"] = Vector2(r - 174, 296)
	cfg["c"] = Vector2(r - 102, 230)
	cfg["stick_pos"] = Vector2(55 - side, 260)


func _view(size: Vector2) -> Dictionary:
	var s: float = minf(size.x / GAME.x, size.y / GAME.y)
	return {"scale": s, "y_offset": (size - GAME * s) / 2.0}


func _to_local(px: Vector2) -> Vector2:
	var v := _view(win)
	return (px - v.y_offset) / v.scale


# --- Entrada -----------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	win = Vector2(get_window().size)
	var v := _view(win)
	# Godot entrega el toque en coordenadas 4:3; se vuelve a píxeles de pantalla.
	var px: Vector2 = v.y_offset + event.position * v.scale
	if event is InputEventScreenTouch:
		if event.pressed:
			fingers[event.index] = {"px": px, "dead": false}
			_touch_down(event.index)
		else:
			fingers.erase(event.index)
	elif fingers.has(event.index):
		fingers[event.index].px = px
		if editing:
			_drag(event.index)
	_update_keys()


func _touch_down(index: int) -> void:
	var px: Vector2 = fingers[index].px
	var p := _to_local(px)
	if editing:
		if _editor_tap(p):
			fingers[index].dead = true
		return
	if _gear_rect().has_point(p):
		if gameplay and _notes_coming():
			# Con notas en camino se va al menu de pausa.
			fingers[index].dead = true
			_pause_into_editor()
		else:
			_open_editor()
		return
	if gameplay:
		if _pause_rect().has_point(p):
			_tap(_key("pause", KEY_BACKSPACE))
			fingers[index].dead = true
			return
		# Un segundo dedo en un carril ya pulsado vuelve a golpear la nota.
		var lane := _lane_at(px)
		if lane >= 0:
			var code := _lane_key(lane)
			if sent.has(code):
				_send(code, false)
				sent.erase(code)


func _update_keys() -> void:
	var want: Dictionary = {}
	var stick_touch = null
	if not editing:
		for f in fingers.values():
			if f.dead:
				continue
			if gameplay:
				var lane := _lane_at(f.px)
				if lane >= 0:
					want[_lane_key(lane)] = true
					lane_glow[lane] = 1.0
				continue
			var p := _to_local(f.px)
			for b in [["z", "menu_accept", KEY_Z], ["x", "menu_cancel", KEY_X], ["c", "", KEY_SHIFT]]:
				if _button_rect(b[0]).has_point(p):
					want[_key(b[1], b[2])] = true
			if _pause_rect().has_point(p):
				want[_key("menu_cancel", KEY_ESCAPE)] = true
			var zones := _stick_zones()
			for dir in zones:
				if zones[dir].has_point(p):
					stick_touch = p
					want[STICK_KEYS[dir]] = true
	if stick_touch == null:
		stick_knob = _knob_rest()
	else:
		var s: float = cfg.stick
		var lo: Vector2 = cfg.stick_pos - Vector2.ONE * (21.0 * s - 10.0)
		var hi: Vector2 = cfg.stick_pos + Vector2.ONE * (39.0 * s - 10.0)
		stick_knob = (stick_touch - Vector2.ONE * (20.5 * s)).clamp(lo, hi)

	for code in sent.keys():
		if not want.has(code):
			_send(code, false)
			sent.erase(code)
	for code in want:
		if not sent.has(code):
			sent[code] = true
			_send(code, true)


func _key(action: String, preferred: Key) -> Key:
	if action.is_empty() or not InputMap.has_action(action):
		return preferred
	var probe := InputEventKey.new()
	probe.keycode = preferred
	probe.physical_keycode = preferred
	if InputMap.event_is_action(probe, action):
		return preferred
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey and ev.keycode != KEY_NONE:
			return ev.keycode
	return preferred


func _lane_key(lane: int) -> Key:
	var defaults := [KEY_LEFT, KEY_DOWN, KEY_UP, KEY_RIGHT]
	return _key("note_" + DIRS[lane], defaults[lane])


func _send(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _tap(code: Key) -> void:
	_send(code, true)
	await get_tree().process_frame
	await get_tree().process_frame
	_send(code, false)


func _release_all() -> void:
	for code in sent.keys():
		_send(code, false)
	sent.clear()
	for f in fingers.values():
		f.dead = true


# --- Zonas -------------------------------------------------------------------

func _button_rect(id: String) -> Rect2:
	return Rect2(cfg[id], Vector2(27, 29) * cfg.bs)


func _knob_rest() -> Vector2:
	return cfg.stick_pos + Vector2.ONE * (9.0 * cfg.stick)


func _stick_zones() -> Dictionary:
	var s: float = cfg.stick
	var p: Vector2 = cfg.stick_pos
	var back := BACK * s
	var area := AREA * s
	var base := 59.0 * s
	var full := back * 2 + base
	return {
		"up": Rect2(p.x - back, p.y - back, full, area + back),
		"down": Rect2(p.x - back, p.y + base - area, full, area + back),
		"left": Rect2(p.x - back, p.y - back, area + back, full),
		"right": Rect2(p.x + base - area, p.y - back, area + back, full),
	}


func _gear_rect() -> Rect2:
	return Rect2(5, 5, 28.5, 37.5)


func _pause_rect() -> Rect2:
	return Rect2(606.5, 5, 28.5, 37.5)


func _hitbox_rect() -> Rect2:
	var w: float = minf(win.x, win.y * HITBOX_RATIOS[cfg.hitbox])
	return Rect2((win.x - w) / 2.0, 0, w, win.y)


func _lane_at(px: Vector2) -> int:
	var r := _hitbox_rect()
	if not r.has_point(px):
		return -1
	return clampi(int((px.x - r.position.x) / (r.size.x / 4.0)), 0, 3)


# --- Estado del juego --------------------------------------------------------

func _is_gameplay() -> bool:
	var tree := get_tree()
	var scene := tree.current_scene
	if tree.paused or scene == null:
		return false
	# Las cinemáticas ponen can_pause en false.
	var can_pause = scene.get("can_pause")
	if can_pause != null and not can_pause:
		return false
	var ps = tree.get_first_node_in_group(&"playstate")
	if ps == null or ps.paused or ps.died:
		return false
	for node in tree.get_nodes_in_group(&"touch_dialogue"):
		if node.dialogue_interact and node.dialogue.is_visible_in_tree():
			return false
	for manager in tree.get_nodes_in_group(&"strums"):
		if manager is StrumManager and not manager.enemy_slot and manager.can_press:
			return true
	return false


func _process(delta: float) -> void:
	win = Vector2(get_window().size)
	if editing and editing_hitbox and not get_tree().paused:
		# El panel no pausa: se cierra si la cancion termina; si llegan tus notas, pausa.
		if not _is_gameplay():
			_close_editor()
		elif _notes_coming():
			_pause_into_editor()
	var now := true if editing and editing_hitbox else _is_gameplay()
	if now != gameplay:
		_release_all()
		gameplay = now
		color_timer = 0.0
		if gameplay and not (editing and editing_hitbox):
			editing = false
	joy_fade = move_toward(joy_fade, 0.0 if gameplay else 1.0, delta / FADE_TIME)
	for i in 4:
		lane_glow[i] = move_toward(lane_glow[i], 0.0, delta / 0.15)
	_update_keys()

	if gameplay:
		color_timer -= delta
		if color_timer <= 0.0:
			color_timer = 0.5
			_update_colors()

	_update_border(delta)
	_draw_screen()
	_draw_hitbox()
	_draw_joystick()


func _update_border(delta: float) -> void:
	var scene := get_tree().current_scene
	if scene != null:
		var id := "menu"
		for entry in LOCATIONS:
			if scene.scene_file_path.contains(entry[0]):
				id = entry[1]
				break
		if id != border_now:
			border_prev = border_now
			border_now = id
			border_mix = 0.0
	border_mix = move_toward(border_mix, 1.0, delta / 0.5)


func _notes_coming() -> bool:
	for manager in get_tree().get_nodes_in_group(&"strums"):
		if not (manager is StrumManager) or manager.enemy_slot or not manager.can_press:
			continue
		for strum in manager.find_children("*", "Node2D", true, false):
			if not (strum is Strum):
				continue
			for note in strum.note_list:
				if is_instance_valid(note) and note.time - GameManager.song_position < NOTE_WARNING:
					return true
	return false


# --- Idioma ------------------------------------------------------------------

func _t(es: String, en: String) -> String:
	return es if cfg.lang == 1 else en


func tr_line(line: String) -> String:
	return ES.LINES.get(line, line) if cfg.lang == 1 else line


func _setup_translation() -> void:
	var idioma := Translation.new()
	idioma.locale = "es"
	for k in ES.UI:
		idioma.add_message(k, ES.UI[k])

	# Letras: la línea N de letras_es.json sustituye a la N-ésima línea distinta del chart.
	var letras = JSON.parse_string(FileAccess.get_file_as_string("res://touch/letras_es.json"))
	var chart = load("res://deltamod/deltamod/playable_songs/feacher/chart/wew-hard.tres")
	if letras is Array and chart:
		var vistas: Array = []
		for e in chart.events:
			if e[1] != "subtitles" or e[2][0] == "" or e[2][0] in vistas:
				continue
			vistas.append(e[2][0])
			var i := vistas.size() - 1
			if i < letras.size() and letras[i] != "":
				idioma.add_message(e[2][0], letras[i])

	TranslationServer.add_translation(idioma)
	_apply_locale()


func _apply_locale() -> void:
	TranslationServer.set_locale("es" if cfg.lang == 1 else "en")


func tr_plain(line: String) -> String:
	var out := tr_line(line)
	var from := "áéíóúÁÉÍÓÚñÑ"
	var to := "aeiouAEIOUnN"
	for i in from.length():
		out = out.replace(from[i], to[i])
	return out.replace("¿", "").replace("¡", "")


# --- Colores de los carriles -------------------------------------------------

func _update_colors() -> void:
	var tree := get_tree()
	for manager in tree.get_nodes_in_group(&"strums"):
		if not (manager is StrumManager) or manager.enemy_slot or not manager.can_press:
			continue
		var skin = manager.note_skin
		if skin == null or skin.notes_texture == null:
			return
		for i in 4:
			if skin.notes_texture.has_animation(DIRS[i]):
				lane_colors[i] = _dominant(skin.notes_texture.get_frame_texture(DIRS[i], 0), FALLBACK_COLORS[i])
		break
	if cfg.color_source != 1 or tree.current_scene == null:
		return
	var frame = tree.current_scene.find_child("note_frame", true, false)
	if frame is AnimatedSprite2D and frame.sprite_frames != null:
		var tex: Texture2D = frame.sprite_frames.get_frame_texture(frame.animation, 0)
		var color: Color = _dominant(tex, Color.WHITE) * frame.modulate * frame.self_modulate
		color.a = 1.0
		lane_colors = [color, color, color, color]


func _dominant(tex: Texture2D, fallback: Color) -> Color:
	if tex == null:
		return fallback
	if color_cache.has(tex):
		return color_cache[tex]
	var img := tex.get_image()
	if img == null:
		return fallback
	if img.is_compressed():
		img.decompress()
	var sum := Vector3.ZERO
	var total := 0.0
	var step := maxi(1, img.get_width() / 48)
	for y in range(0, img.get_height(), step):
		for x in range(0, img.get_width(), step):
			var c := img.get_pixel(x, y)
			var weight := c.a * c.s * c.v
			sum += Vector3(c.r, c.g, c.b) * weight
			total += weight
	var out := fallback
	if total > 0.5:
		sum /= total
		out = Color(sum.x, sum.y, sum.z)
	color_cache[tex] = out
	return out


# --- Dibujo ------------------------------------------------------------------

func _tex(item: RID, rect: Rect2, tex: Texture2D, src: Rect2, alpha := 1.0) -> void:
	RenderingServer.canvas_item_add_texture_rect_region(item, rect, tex.get_rid(), src, Color(1, 1, 1, alpha))


func _rect(item: RID, rect: Rect2, color: Color) -> void:
	RenderingServer.canvas_item_add_rect(item, rect, color)


func _draw_screen() -> void:
	if win != attached_size:
		attached_size = win
		RenderingServer.viewport_set_size(vp, int(win.x), int(win.y))
		RenderingServer.viewport_attach_to_screen(vp, Rect2(Vector2.ZERO, win))
	RenderingServer.canvas_item_clear(back_item)
	RenderingServer.canvas_item_clear(game_item)
	_rect(back_item, Rect2(Vector2.ZERO, win), Color.BLACK)

	var v := _view(win)
	var game := Rect2(v.y_offset, GAME * v.scale)
	var mode: int = cfg.border
	var wide_screen := win.x / win.y > GAME.x / GAME.y + 0.01

	if wide_screen and mode >= 2:
		# Igual que Kristal: lienzo 960x540 con el juego 640x480 en el centro.
		var bs: float = minf(win.x / BORDER.x, win.y / BORDER.y)
		var frame := Rect2((win - BORDER * bs) / 2.0, BORDER * bs)
		game = Rect2((win - GAME * bs) / 2.0, GAME * bs)
		if mode == 3:
			_tex(back_item, frame, borders.simple, Rect2(Vector2.ZERO, borders.simple.get_size()))
		else:
			for layer in [[border_prev, 1.0], [border_now, border_mix]]:
				var tex: Texture2D = borders[layer[0]]
				_tex(back_item, frame, tex, Rect2(Vector2.ZERO, tex.get_size()), layer[1])
		_rect(back_item, game, Color.BLACK)
	elif wide_screen and mode == 1:
		# Wide: juego a todo el alto y el arte a los lados, sin deformarlo.
		# Se escala igual en ambos ejes y se recorta lo que sobra.
		var side: float = v.y_offset.x
		var art: float = maxf(side / 320.0, win.y / 960.0)
		var crop := Vector2(side, win.y) / art
		var top: float = 540.0 - crop.y / 2.0
		for layer in [[border_prev, 1.0], [border_now, border_mix]]:
			var tex: Texture2D = borders[layer[0]]
			_tex(back_item, Rect2(0, 0, side, win.y), tex,
					Rect2(Vector2(320.0 - crop.x, top), crop), layer[1])
			_tex(back_item, Rect2(win.x - side, 0, side, win.y), tex,
					Rect2(Vector2(1600.0, top), crop), layer[1])

	var root := get_tree().root
	var filter := RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	if absf(game.size.y - GAME.y * v.scale) > 1.0:
		filter = RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	RenderingServer.canvas_item_set_default_texture_filter(game_item, filter)
	RenderingServer.canvas_item_add_texture_rect(game_item, game,
			RenderingServer.viewport_get_texture(root.get_viewport_rid()))


func _draw_hitbox() -> void:
	RenderingServer.canvas_item_clear(hit_item)
	var fade := 1.0 - joy_fade
	if fade <= 0.0:
		return
	var r := _hitbox_rect()
	var w := r.size.x / 4.0
	var line := maxf(2.0, win.y / 240.0)
	for i in 4:
		var lane := Rect2(r.position.x + w * i, 0, w, r.size.y)
		var color: Color = lane_colors[i]
		var alpha: float = cfg.hit_alpha * fade
		color.a = alpha
		_rect(hit_item, Rect2(lane.position.x, lane.end.y - line * 4, w, line * 4), color)
		_rect(hit_item, Rect2(lane.position.x, 0, line, lane.size.y), color)
		_rect(hit_item, Rect2(lane.end.x - line, 0, line, lane.size.y), color)
		if lane_glow[i] > 0.0:
			# Degradado hacia arriba, como la hitbox de FNF.
			for step in 16:
				color.a = alpha * lane_glow[i] * (step + 1) / 16.0
				_rect(hit_item, Rect2(lane.position.x, lane.size.y * step / 16.0, w, lane.size.y / 16.0), color)


func _sprite(src: Rect2, pos: Vector2, scale: float, alpha: float) -> void:
	_tex(joy_item, Rect2(pos, src.size * scale), atlas, src, alpha)


## pos es la esquina superior izquierda, como love.graphics.print.
func _text(text: String, pos: Vector2) -> void:
	font.draw_string(joy_item, pos + Vector2(0, font.get_ascent(24)), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 24, Color(1, 1, 1, 0.9))


func _label(text: String, cx: float, cy: float) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 24).x
	_text(text, Vector2(floorf(cx - width / 2.0), cy - 12))


func _draw_joystick() -> void:
	RenderingServer.canvas_item_clear(joy_item)
	var v := _view(win)
	RenderingServer.canvas_item_set_transform(joy_item,
			Transform2D(0.0, Vector2.ONE * v.scale, 0.0, v.y_offset))
	if editing:
		_draw_editor()
	var fade := joy_fade
	if fade > 0.0 and not (editing and editing_hitbox):
		var a: float = cfg.alpha * fade
		for b in [["z", "menu_accept", KEY_Z, 104], ["x", "menu_cancel", KEY_X, 133], ["c", "", KEY_SHIFT, 162]]:
			var row := 31 if sent.has(_key(b[1], b[2])) else 0
			_sprite(Rect2(b[3], row, 27, 29), cfg[b[0]], cfg.bs, a)
		_sprite(Rect2(0, 61 * cfg.type, 59, 59), cfg.stick_pos, cfg.stick, a)
		var knob := Rect2(61, 0, 41, 41) if cfg.type == 0 else Rect2(0, 122, 41, 41)
		_sprite(knob, stick_knob, cfg.stick, a)
	# Engranaje y volver: visibles en ambos modos, siempre en el mismo sitio.
	_sprite(Rect2(61, 43, 19, 24), _gear_rect().position, 1.5, cfg.alpha)
	_sprite(Rect2(144, 96, 19, 24), _pause_rect().position, 1.5, cfg.alpha)


# --- Panel de configuración --------------------------------------------------

## [clave, texto, centro x del texto], con las posiciones del panel de Kristal.
func _rows() -> Array:
	if editing_hitbox:
		return [["hitbox", _t("Tam. hitbox", "Hitbox size"), 199], ["hit_alpha", _t("Opac. hitbox", "Hitbox alpha"), 197],
				["color_source", _t("Color hitbox", "Hitbox color"), 195]]
	return [["bs", _t("Tam. Botones", "Button size"), 199], ["stick", _t("Tam. Análogo", "Stick size"), 197],
			["type", _t("Tipo de Joy.", "Stick type"), 195], ["alpha", _t("Opacidad", "Opacity"), 213]]


## Texto del valor actual; también lo usa el menú Options del juego.
func option_text(key: String) -> String:
	match key:
		"type": return [_t("Análogo", "Stick"), _t("Cruceta", "D-pad")][cfg.type]
		"lang": return ["English", "Espanol"][cfg.lang]
		"hitbox": return HITBOX_NAMES[cfg.hitbox]
		"color_source": return [_t("Notas", "Notes"), _t("Marco", "Frame")][cfg.color_source]
		"border": return BORDER_NAMES[cfg.border]
	return str(cfg[key])


## Cambia un ajuste un paso y lo guarda.
func change_option(key: String, dir: int) -> void:
	match key:
		"bs": cfg.bs = snappedf(clampf(cfg.bs + 0.1 * dir, 1.0, 3.0), 0.1)
		"stick": cfg.stick = snappedf(clampf(cfg.stick + 0.1 * dir, 1.0, 4.0), 0.1)
		"alpha": cfg.alpha = snappedf(clampf(cfg.alpha + 0.05 * dir, 0.0, 1.0), 0.05)
		"hit_alpha": cfg.hit_alpha = snappedf(clampf(cfg.hit_alpha + 0.05 * dir, 0.0, 1.0), 0.05)
		"border": cfg.border = posmod(cfg.border + dir, 4)
		_: cfg[key] = posmod(cfg[key] + dir, 2)
	stick_knob = _knob_rest()
	_apply_locale()
	_save_config()


func _draw_editor() -> void:
	_rect(joy_item, Rect2(Vector2.ZERO, GAME), Color(0, 0, 0, 0.4))
	_label("Config. Hitbox" if editing_hitbox else _t("Config. Táctil", "Touch Config"), 320, 33)
	var rows := _rows()
	for i in rows.size():
		var y := 75 + i * 46
		var key: String = rows[i][0]
		_label(rows[i][1], rows[i][2], y + 9)
		_tex(joy_item, Rect2(459.5, y, 82, 18), atlas, Rect2(142, 83, 41, 9), 0.9)
		var value: String = option_text(key)
		if key == "type":
			value = str(cfg.type)
		elif key == "hitbox":
			value = "M" if cfg.hitbox == 0 else "L"
		_text(value, Vector2(477, y - 4))
	if not editing_hitbox:
		_label(_t("Usar Mando", "Use Gamepad"), 322, 288)
	_label(_t("REINICIAR", "RESET"), 321, 424)


func _editor_tap(p: Vector2) -> bool:
	if _gear_rect().has_point(p) or _pause_rect().has_point(p):
		_close_editor()
		return true
	if not editing_hitbox and Rect2(250, 274, 144, 28).has_point(p):
		cfg.alpha = 0.0
		return true
	if Rect2(250, 410, 144, 28).has_point(p):
		if editing_hitbox:
			for key in ["hitbox", "hit_alpha", "color_source"]:
				cfg[key] = DEFAULTS[key]
		else:
			for key in ["bs", "stick", "type", "alpha"]:
				cfg[key] = DEFAULTS[key]
			_default_positions()
			stick_knob = _knob_rest()
		return true
	var rows := _rows()
	for i in rows.size():
		var y := 75 + i * 46
		if Rect2(451.5, y - 8, 26, 34).has_point(p):
			change_option(rows[i][0], -1)
			return true
		if Rect2(523.5, y - 8, 26, 34).has_point(p):
			change_option(rows[i][0], 1)
			return true
	return false


func _open_editor() -> void:
	editing_hitbox = gameplay
	editing = true
	_release_all()


## Abre el menu de pausa y deja encima el panel de controles.
func _pause_into_editor() -> void:
	if pausing:
		return
	pausing = true
	editing = false
	await _tap(_key("pause", KEY_BACKSPACE))
	await get_tree().process_frame
	pausing = false
	if get_tree().paused:
		editing_hitbox = true
		editing = true
		_release_all()


## Con el panel abierto se pueden arrastrar Z, X, C y el joystick.
func _drag(index: int) -> void:
	if editing_hitbox or fingers[index].dead:
		return
	var p := _to_local(fingers[index].px)
	for id in ["z", "x", "c"]:
		if _button_rect(id).grow(12).has_point(p):
			cfg[id] = p - Vector2(13.5, 14.5) * cfg.bs
			return
	if Rect2(cfg.stick_pos, Vector2.ONE * 59.0 * cfg.stick).has_point(p):
		cfg.stick_pos = p - Vector2.ONE * 29.5 * cfg.stick
		stick_knob = _knob_rest()


func _close_editor() -> void:
	editing = false
	_save_config()
	_release_all()
