extends Node2D
# The Lamp's jumpscare: you turn to ash in its light and the screen goes white.
# Created by world.gd while the game is paused.

const SPACING := 7.0
var bits := []
var time := 0.0
var white := 0.0
var beam := 0.0

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 100

# turns the player's current frame into little squares
func setup(sprite: AnimatedSprite2D):
	var texture := sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
	var xf := get_viewport().get_canvas_transform() * sprite.global_transform
	var image := texture.get_image()
	if image.is_compressed():
		image.decompress()
	var size := Vector2(image.get_size())
	var step := maxf(SPACING / maxf(xf.get_scale().x, 0.01), 2.0)
	var y := step / 2.0
	while y < size.y:
		var x := step / 2.0
		while x < size.x:
			var px := image.get_pixel(int(x), int(y))
			if px.a > 0.5:
				var local := Vector2(size.x - x if sprite.flip_h else x, y) - size / 2.0
				bits.append({
					"pos": xf * local,
					"vel": Vector2(randf_range(-60, 60), randf_range(-260, -60)),
					"start": 0.35 + (y / size.y) * 0.7 + randf() * 0.15,    # from the head down
					"color": px,
				})
			x += step
		y += step

func run(sound: AudioStreamPlayer):
	if sound:
		sound.play()
	var calm: bool = gameManager.reduce_flashing
	var t := create_tween()
	t.tween_property(self, "beam", 1.0, 0.6 if calm else 0.25)
	t.tween_property(self, "white", 1.0, 1.2 if calm else 0.8).set_delay(0.35).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	await t.finished
	await get_tree().create_timer(0.9).timeout

func _process(delta):
	time += delta
	for b in bits:
		if time > b["start"]:
			b["vel"] += Vector2(randf_range(-400, 400), -500) * delta
			b["pos"] += b["vel"] * delta
	queue_redraw()

func _draw():
	var screen := get_viewport_rect()
	draw_rect(screen, Color(1.0, 0.86, 0.72, beam))
	for b in bits:
		var age: float = maxf(time - b["start"], 0.0)
		var c: Color = b["color"].lerp(Color(0.12, 0.04, 0.02), clampf(time * 2.5, 0.0, 1.0))
		c.a = clampf(1.0 - age * 1.4, 0.0, 1.0)
		var s := SPACING * 1.15 * (1.0 - clampf(age, 0.0, 0.8))
		draw_rect(Rect2(b["pos"] - Vector2(s, s) / 2.0, Vector2(s, s)), c)
	draw_rect(screen, Color(1, 1, 1, white))
