extends AudioStreamPlayer

# Cambia el grito y las palabras de la intro según el idioma.
const R := "res://deltamod/deltamod/assets/scenes/start/resources/tenna/transition/"
const ANIMS := ["default", "2", "3", "4"]


func _ready() -> void:
	var es: bool = TouchControls.cfg.lang == 1
	var snd: AudioStream = load("res://touch/es_tv/tele_en_punto_ES.wav" if es else R + "textbox/snd_its_tv_time.wav")
	stream = snd

	# Sirve para el menú y para la canción: busca los AnimationPlayer hermanos.
	for node in get_parent().get_children():
		if not (node is AnimationPlayer):
			continue
		for anim_name in node.get_animation_list():
			var anim: Animation = node.get_animation(anim_name)
			for t in anim.get_track_count():
				if anim.track_get_type(t) == Animation.TYPE_AUDIO and str(anim.track_get_path(t)).ends_with("SndItsTvTime"):
					for k in anim.track_get_key_count(t):
						anim.audio_track_set_key_stream(t, k, snd)

	var txt: AnimatedSprite2D = get_node("../momy im jefy/tvtimetxt")
	for i in ANIMS.size():
		var path: String = "res://touch/es_tv/tele%d.png" % (i + 1) if es else R + "tv_time/tvtimetxt%d.png" % (i * 2 + 1)
		txt.sprite_frames.set_frame(ANIMS[i], 0, load(path))
