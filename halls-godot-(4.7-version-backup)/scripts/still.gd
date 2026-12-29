extends Node2D
# STILL: a stationary floating eye. It never moves; it punishes the player for moving in its sight.
# Created by world.gd (spawn_still). Tuning lives in gameManager.gd (STILL_* constants).

enum State { IDLE, SCANNING, LEAVING }

# ---------- visuals ----------
const EYE_RX := 34.0                         # eye is a horizontally stretched ellipse
const EYE_RY := 22.0
const RING_RADII := [1.7, 2.2, 2.75]         # orbit size, relative to the eye
const RING_COUNTS := [9, 13, 17]             # meat clumps per ring
const RING_SPEEDS := [0.5, -0.35, 0.25]      # radians / second (negative = other direction)
const RING_TILTS := [0.0, 0.12, -0.1]
const DEBUG_DRAW := false                    # true = shows its detection range
const GLOW_COLOR := Color(0.72, 0.07, 0.08)   # same as the sclera
const GLOW_ENERGY := 2.0                      # keep it subtle
const GLOW_SIZE := 2.5                        # texture_scale: 1.0 = 256 px wide, so 1.8 is about 230 px radius

var glow: PointLight2D

# change these paths to your own sounds (nothing plays if the file doesn't exist)
const IDLE_SOUND_PATH := "res://raw_assets/audio/sfx/entities/still/still_idle1.wav"
const SPOT_SOUND_PATH := "res://raw_assets/audio/still_spot.ogg"
const IDLE_ALERT_PITCH := 1.6    # idle sound pitch while it's staring at you
const IDLE_ALERT_VOLUME := 4.0   # extra dB while alerted (set to 0.0 to disable)

var state := State.IDLE
var time := 0.0
var life_total := 10.0
var life_left := 10.0
var idle_left := 0.7
var hit_cooldown := 0.0
var silenced := false

var player = null
var last_player_pos := Vector2.ZERO
var have_last_pos := false

var look := Vector2.ZERO          # where the pupil points, -1..1 on both axes
var look_target := Vector2.ZERO
var look_timer := 0.0
var pupil_scale := 1.0
var alert := 0.0                  # 1.0 right after spotting movement, fades out
var jolt := Vector2.ZERO
var bob := 0.0

var scare_mode := false      # set by world.gd before add_child: this copy only exists for the jumpscare
var meat_time := 0.0         # drives the meat orbits (separate from `time` so it can speed up)
var meat_speed := 1.0        # orbit speed multiplier
var meat_jerk := 0.0         # random jitter per clump, per frame
var meat_spread := 1.0       # orbit radius multiplier (meat flying away)
var meat_alpha := 1.0
var scare_jolt := 0.0        # screen shake of the eye, in pixels

var clumps := []
var veins := []
var idle_player: AudioStreamPlayer2D
var spot_player: AudioStreamPlayer2D

func _ready():
	if scare_mode:
		process_mode = Node.PROCESS_MODE_ALWAYS   # the game is paused during a jumpscare
		z_index = 100
		_build_visuals()
		return
	z_index = 20
	modulate.a = 0.0
	life_total = randf_range(gameManager.STILL_LIFETIME.x, gameManager.STILL_LIFETIME.y)
	life_left = life_total
	idle_left = randf_range(gameManager.STILL_IDLE_TIME.x, gameManager.STILL_IDLE_TIME.y)
	player = get_tree().get_first_node_in_group("player")
	_build_visuals()
	_build_audio()
	_build_glow()
	create_tween().tween_property(self, "modulate:a", 1.0, 0.25)

# the room (our parent) got freed, or we left: make sure the closets stop being dangerous
func _exit_tree():
	if scare_mode:
		return
	gameManager.still_active = false
	gameManager.still_trap_closet = null
	gameManager.still_exit_punish = false

# ---------- setup ----------

func _meat_color(rng: RandomNumberGenerator) -> Color:
	var h = fposmod(rng.randf_range(-0.03, 0.03), 1.0)
	return Color.from_hsv(h, rng.randf_range(0.45, 0.7), rng.randf_range(0.55, 0.85))

func _build_visuals():
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for r in RING_RADII.size():
		var n: int = RING_COUNTS[r]
		for i in n:
			var subs := []
			for j in rng.randi_range(3, 5):
				subs.append({
					"off": Vector2(rng.randf_range(-6.0, 6.0), rng.randf_range(-5.0, 5.0)),
					"r": rng.randf_range(3.5, 7.5),
					"col": _meat_color(rng),
				})
			clumps.append({
				"ring": r,
				"angle": TAU * i / n + rng.randf_range(-0.2, 0.2),
				"wob": rng.randf() * TAU,
				"scale": rng.randf_range(0.8, 1.3),
				"subs": subs,
			})
	for i in 14:
		veins.append({"angle": rng.randf() * TAU, "len": rng.randf_range(0.35, 0.7)})

func _build_audio():
	idle_player = AudioStreamPlayer2D.new()
	idle_player.max_distance = gameManager.STILL_RANGE * 2.5
	add_child(idle_player)
	if ResourceLoader.exists(IDLE_SOUND_PATH):
		idle_player.stream = load(IDLE_SOUND_PATH)
		idle_player.finished.connect(idle_player.play)   # loops even if the file isn't set to loop
		idle_player.play()

	spot_player = AudioStreamPlayer2D.new()
	spot_player.max_distance = gameManager.STILL_RANGE * 2.5
	add_child(spot_player)
	if ResourceLoader.exists(SPOT_SOUND_PATH):
		spot_player.stream = load(SPOT_SOUND_PATH)

func _build_glow():
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	grad.colors = PackedColorArray([Color.WHITE, Color(0.3, 0.3, 0.3), Color.BLACK])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 256
	tex.height = 256
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)

	glow = PointLight2D.new()
	glow.texture = tex
	glow.texture_scale = GLOW_SIZE
	glow.color = GLOW_COLOR
	glow.energy = 0.0          # _process raises it as the Still fades in
	add_child(glow)

# ---------- behaviour ----------

func _process(delta):
	if scare_mode:
		_process_scare(delta)
		return
	if gameManager.is_dying:
		_silence()
		return
	if get_tree().paused:
		return
	time += delta
	meat_time += delta * meat_speed
	alert = move_toward(alert, 0.0, delta * 1.5)
	jolt = jolt.lerp(Vector2.ZERO, 1.0 - exp(-14.0 * delta))
	bob = sin(time * 1.4) * 4.0

	match state:
		State.IDLE:
			# the pupil rests in the middle for a moment after appearing
			look = look.lerp(Vector2.ZERO, 1.0 - exp(-8.0 * delta))
			idle_left -= delta
			if idle_left <= 0.0:
				state = State.SCANNING
				look_timer = 0.0
		State.SCANNING:
			look_timer -= delta
			if look_timer <= 0.0 and alert <= 0.0:
				look_target = Vector2.from_angle(randf() * TAU) * randf_range(0.35, 1.0)
				look_timer = randf_range(0.25, 0.7)
			look = look.lerp(look_target, 1.0 - exp(-9.0 * delta))

	var target_pupil := 1.0 if state == State.IDLE else lerpf(0.8, 0.4, alert)
	pupil_scale = lerpf(pupil_scale, target_pupil, 1.0 - exp(-12.0 * delta))

	if state != State.LEAVING:
		life_left -= delta
		if life_left <= 0.0:
			_leave()
	# glow follows the eye, fades with it, breathes slowly and flares when alerted
	var pulse := 1.0 + 0.12 * sin(time * 2.1)
	glow.position = Vector2(0.0, bob) + jolt
	glow.energy = GLOW_ENERGY * modulate.a * pulse * (1.0 + alert * 0.7)
	glow.color = GLOW_COLOR.lerp(Color(1.0, 0.3, 0.25), alert * 0.5)
	# idle sound rises while alerted and settles back down as `alert` fades
	if state != State.LEAVING:
		idle_player.pitch_scale = lerpf(1.0, IDLE_ALERT_PITCH, alert)
		idle_player.volume_db = lerpf(0.0, IDLE_ALERT_VOLUME, alert)
	queue_redraw()

func _physics_process(delta):
	if scare_mode:
		return
	# (raycasts must happen in the physics step)
	if get_tree().paused or gameManager.is_dying or delta <= 0.0:
		return
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player")
		if player == null:
			return

	hit_cooldown = maxf(hit_cooldown - delta, 0.0)

	# how fast did the player move? (velocity OR actual displacement, whichever is bigger)
	var speed := 0.0
	if have_last_pos:
		speed = (player.global_position - last_player_pos).length() / delta
	if "velocity" in player:
		speed = maxf(speed, player.velocity.length())
	last_player_pos = player.global_position
	have_last_pos = true

	if state != State.SCANNING:
		return
	if player.get("is_hiding") == true:
		return            # a hidden player can't be seen
	# crouching or standing up counts as movement, even with zero speed
	var crouch_changed := false
	crouch_changed = Input.is_action_just_pressed("crouch") \
		or (Input.is_action_just_released("crouch") and not gameManager.toggle_crouch)

	if (speed > gameManager.STILL_MOVE_SPEED or crouch_changed) and _can_see(player.global_position):
		_on_movement_spotted()

# range + walls: a wall between the eye and the player blocks the view
func _can_see(target: Vector2) -> bool:
	if global_position.distance_to(target) > gameManager.STILL_RANGE:
		return false
	var query := PhysicsRayQueryParameters2D.create(global_position, target, gameManager.STILL_WALL_MASK)
	if player is CollisionObject2D:
		query.exclude = [player.get_rid()]
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

func _on_movement_spotted():
	var dir: Vector2 = (player.global_position - global_position)
	look_target = (dir / maxf(dir.length(), 1.0)).limit_length(1.0)
	alert = 1.0
	if hit_cooldown > 0.0:
		return
	hit_cooldown = gameManager.STILL_HIT_COOLDOWN
	# movement pushes the despawn timer back, but never past the time it was rolled with
	life_left = minf(life_left + gameManager.STILL_MOVE_TIME_BONUS, life_total)
	jolt = Vector2(randf_range(-6.0, 6.0), randf_range(-4.0, 4.0))
	if spot_player.stream:
		spot_player.pitch_scale = randf_range(0.9, 1.1)
		spot_player.play()
	gameManager.damage_player(gameManager.STILL_HIT_DAMAGE, "Still", false)

func _leave():
	state = State.LEAVING
	var t = create_tween().set_parallel(true)
	t.tween_property(self, "modulate:a", 0.0, 0.6)
	t.tween_property(idle_player, "volume_db", -40.0, 0.6)
	t.chain().tween_callback(queue_free)
	# the closets become safe the moment it starts leaving
	gameManager.still_active = false
	gameManager.still_trap_closet = null
	gameManager.still_exit_punish = false

# ---------- drawing ----------

# a circle squashed into the eye's ellipse shape
func _ellipse(center: Vector2, radius: float, color: Color) -> void:
	draw_set_transform(center, 0.0, Vector2(1.0, EYE_RY / EYE_RX))
	draw_circle(Vector2.ZERO, radius, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw():
	var center := Vector2(0.0, bob) + jolt

	# faint red glow
	for i in 4:
		_ellipse(center, EYE_RX * (3.6 - i * 0.7), Color(0.8, 0.0, 0.0, 0.035))

	# orbiting meat, drawn first so the eye sits in front of it
	if meat_alpha > 0.0:
		for c in clumps:
			var r: int = c["ring"]
			var a: float = c["angle"] + RING_SPEEDS[r] * meat_time
			var k: float = RING_RADII[r] * meat_spread * (1.0 + 0.06 * sin(time * 1.3 + c["wob"]))
			var p := Vector2(cos(a) * EYE_RX * k, sin(a) * EYE_RY * k).rotated(RING_TILTS[r]) + center
			if meat_jerk > 0.0:
				p += Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * meat_jerk
			var s: float = c["scale"] * (1.0 + 0.08 * sin(time * 2.0 + c["wob"]))
			for sub in c["subs"]:                                   # dark outline pass
				var outline: Color = sub["col"].darkened(0.55)
				outline.a = meat_alpha
				draw_circle(p + sub["off"] * s, sub["r"] * s + 1.5, outline)
			for sub in c["subs"]:                                   # fill pass
				var fill: Color = sub["col"]
				fill.a = meat_alpha
				draw_circle(p + sub["off"] * s, sub["r"] * s, fill)

	# the eye
	_ellipse(center, EYE_RX + 3.0, Color(0.22, 0.0, 0.02))
	_ellipse(center, EYE_RX, Color(0.72, 0.07, 0.08).lerp(Color(1.0, 0.3, 0.25), alert * 0.5))
	_ellipse(center, EYE_RX * 0.8, Color(0.85, 0.13, 0.12))

	# veins + iris + pupil are drawn in "eye space" so they follow the ellipse
	draw_set_transform(center, 0.0, Vector2(1.0, EYE_RY / EYE_RX))
	for v in veins:
		var dir := Vector2.from_angle(v["angle"])
		draw_line(dir * EYE_RX * 0.98, dir * EYE_RX * (0.98 - v["len"]), Color(0.35, 0.0, 0.04, 0.8), 1.2)
	var p := look.limit_length(1.0) * EYE_RX * 0.38
	if alert > 0.0:
		p += Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * alert * 1.5
	draw_circle(p, EYE_RX * 0.52, Color(0.45, 0.02, 0.03))
	draw_circle(p, EYE_RX * 0.46, Color(1.0, 0.2, 0.08).lerp(Color(1.0, 0.6, 0.3), alert))
	draw_circle(p, EYE_RX * 0.23 * pupil_scale, Color(0.02, 0.0, 0.0))
	draw_circle(p + Vector2(-5.0, -6.0), 2.6, Color(1.0, 1.0, 1.0, 0.55))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if DEBUG_DRAW:
		draw_arc(Vector2.ZERO, gameManager.STILL_RANGE, 0.0, TAU, 96, Color(1.0, 0.0, 0.0, 0.35), 2.0)

# stops every sound the Still makes, for good
func _silence():
	if silenced:
		return
	silenced = true
	if idle_player.finished.is_connected(idle_player.play):
		idle_player.finished.disconnect(idle_player.play)   # stop the idle loop restarting itself
	idle_player.stop()
	spot_player.stop()

func _process_scare(delta):
	time += delta
	meat_time += delta * meat_speed
	alert = 1.0                                   # bright, staring eye
	bob = 0.0
	look = look.lerp(Vector2.ZERO, 1.0 - exp(-20.0 * delta))
	# shake in screen pixels, so it doesn't explode as the eye grows
	jolt = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * scare_jolt / maxf(scale.x, 0.01)
	queue_redraw()

# The jumpscare: grows from where it is, flies to the center, meat whirls then bursts off, only the eye is left.
# Awaits until everything is done (and until `sound` finishes, if given).
func run_jumpscare(sound: AudioStreamPlayer = null) -> void:
	var vp := get_viewport_rect().size
	var end_scale := vp.x * 0.8 / (EYE_RX * 2.0)      # the eye ends up ~80% of the screen width

	# phase 1: rush to the center while growing; the meat orbits faster and jerks around
	var t1 := create_tween().set_parallel(true)
	t1.tween_property(self, "position", vp / 2.0, 0.4).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	t1.tween_property(self, "scale", Vector2.ONE * end_scale * 0.3, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	t1.tween_property(self, "meat_speed", 10.0, 0.5)
	t1.tween_property(self, "meat_jerk", 10.0, 0.5)
	t1.tween_property(self, "scare_jolt", 14.0, 0.5)
	await t1.finished

	# phase 2: the meat bursts outward and vanishes, the eye swells and its pupil shrinks
	var t2 := create_tween().set_parallel(true)
	t2.tween_property(self, "meat_spread", 6.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t2.tween_property(self, "meat_alpha", 0.0, 0.4).set_delay(0.1)
	t2.tween_property(self, "scale", Vector2.ONE * end_scale, 0.6).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	t2.tween_property(self, "pupil_scale", 0.3, 0.4)
	t2.tween_property(self, "scare_jolt", 24.0, 0.5)
	await t2.finished
	meat_alpha = 0.0

	# phase 3: just the eye, staring, until the sound is done
	var hold := 0.0
	while hold < 0.8 or (sound != null and sound.playing and hold < 6.0):
		await get_tree().create_timer(0.05).timeout
		hold += 0.05
