extends Node2D

# Réplica de obj_tenna_tv_time (ch3.win): Step y Draw a 30 fps.
const FPS := 30.0
const TIMES := [0.0, 1.2, 2.0, 2.85]        # timestamps originales
const ANCHORS := [Vector2(79, 65), Vector2(179, 64), Vector2(233, 68), Vector2(386, 63)]
const ORIGINS := [Vector2(66, 45), Vector2(24, 35), Vector2(52, 41), Vector2(89, 47)]
const REVEAL := [165.0, 210.0, 310.0, 505.0] # hasta dónde se ven las luces
const CENTER := Vector2(239, 64)             # encaja el lienzo original en el del proyecto

var bg: CanvasItem
var txt: CanvasItem
var words: Array[Texture2D] = []
var lights: Array[Texture2D] = []
var time := 0.0
var idle := 1.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for i in 4:
		words.append(load("res://touch/es_tv/word%d.png" % (i + 1)))
	for i in 2:
		lights.append(load("res://touch/es_tv/lights%d.png" % i))
	visible = false


func _process(delta: float) -> void:
	if bg.is_visible_in_tree() or txt.is_visible_in_tree():
		time = 0.0 if idle > 0.3 else time + delta
		idle = 0.0
		visible = true
		queue_redraw()
	else:
		idle += delta
		time += delta
		if idle > 0.3:
			visible = false


func _draw() -> void:
	var frame := floori(time * FPS)
	var shown := 0
	for t in TIMES:
		if frame >= roundi(t * FPS):
			shown += 1
	if shown == 0:
		return

	var light: Texture2D = lights[int(frame * 0.2) % 2]
	var w: float = REVEAL[shown - 1]
	draw_texture_rect_region(light, Rect2(-CENTER, Vector2(w, 141)), Rect2(0, 0, w, 141))
	if w < 505.0:  # las tapas originales solo miden 130 px de alto
		draw_texture_rect_region(light, Rect2(Vector2(w, 130) - CENTER, Vector2(505 - w, 11)), Rect2(w, 130, 505 - w, 11))

	for i in shown:
		var age := frame - roundi(TIMES[i] * FPS)
		var s := maxf(1.0, 3.0 - 0.4 * (age + 1))  # escala 3 -> 1
		draw_set_transform(ANCHORS[i] - CENTER, 0.0, Vector2(s, s))
		draw_texture(words[i], -ORIGINS[i])
	draw_set_transform(Vector2.ZERO)
