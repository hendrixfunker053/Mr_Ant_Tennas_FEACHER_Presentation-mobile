extends AudioStreamPlayer

# En español: grito doblado y la animación original de la traducción.


func _ready() -> void:
	var es: bool = TouchControls.cfg.lang == 1
	var snd: AudioStream = load("res://touch/es_tv/tele_en_punto_ES.wav" if es else "res://deltamod/deltamod/assets/scenes/start/resources/tenna/transition/textbox/snd_its_tv_time.wav")
	stream = snd
	for node in get_parent().get_children():
		if not (node is AnimationPlayer):
			continue
		for anim_name in node.get_animation_list():
			var anim: Animation = node.get_animation(anim_name)
			for t in anim.get_track_count():
				if anim.track_get_type(t) == Animation.TYPE_AUDIO and str(anim.track_get_path(t)).ends_with("SndItsTvTime"):
					for k in anim.track_get_key_count(t):
						anim.audio_track_set_key_stream(t, k, snd)

	if not es:
		return
	var jefe: Node2D = get_node("../momy im jefy")
	var bg: AnimatedSprite2D = jefe.get_node("tvtimebg")
	var txt: AnimatedSprite2D = jefe.get_node("tvtimetxt")
	bg.self_modulate.a = 0.0
	txt.self_modulate.a = 0.0

	var intro: Node2D = load("res://touch/es_tv/tv_time_es.gd").new()
	intro.bg = bg
	intro.txt = txt
	intro.position = bg.position
	intro.scale = bg.scale
	intro.z_index = bg.z_index
	jefe.add_child.call_deferred(intro)
