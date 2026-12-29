extends Node2D

@onready var player = $Player
@onready var camera = $Player/Camera2D
@onready var fade_rect = $FadeOverlay/FadeRect
@onready var jumpscare_overlay = $JumpscareOverlay
@onready var jumpscare_idle = $JumpscareOverlay/WhiskIdle
@onready var jumpscare_scare = $JumpscareOverlay/WhiskScare
@onready var jumpscare_sound = $JumpscareOverlay/WhiskJumpscareSound
@onready var jumpscare_background = $JumpscareOverlay/JumpscareBackground
@onready var darkness = $Darkness
@onready var murk_darkness = $MurkLayer/MurkDarkness
@onready var get_out: TextureRect = $WarningEffectOverlay/GetOut
var is_dying := false         # true from the moment you're caught until you restart
var jumpscare_busy := false   # true while a jumpscare you SURVIVE (Murk's first hit) is playing
@onready var murk_scare = $JumpscareOverlay/MurkScare
var murk_scare_base_scale := Vector2.ONE
var murk_scare_base_pos := Vector2.ZERO
var whisk_scare_base_scale := Vector2.ONE
var jumpscare_bg_base_color := Color.BLACK
@export var test_room: PackedScene          # leave empty for normal play
@export var test_room_index: int = -1       # which room number gets it (-1 = off)

# STASH

var flash_id := 0
var stash_dim := 0.0                 # 0 = normal, 1 = pitch black
var base_darkness_color := Color.WHITE
var dim_tween: Tween
var dim_spike := 0.0   # momentary extra darkness while a flash is showing

# MURK

const MURK_SCENE = preload("res://murk.tscn")
@export var murk_jumpscare_texture: TextureRect
@export var murk_jumpscare_sound: AudioStreamPlayer
const MURK_FIRST_DELAY := Vector2(2.0, 7.0)
const MURK_REPEAT_DELAY := Vector2(10.0, 20.0)
@export_range(0.0, 1.0) var murk_chance := 0.9
var murk_instance = null
var murk_countdown := -1.0    # -1 = no Murk scheduled
const MURK_BROKEN_THRESHOLD := 0.5   # fraction of broken lamps that makes a room dark enough (0.01 = any broken lamp)
const MURK_DURING_ENTITY := true     # false = Murk waits until Whisk's event is over
var murk_rolled := false             # true once this room visit has already rolled for a Murk
const MURK_FLASHLIGHT_SLOWDOWN := 0.4      # the countdown ticks at 40% speed while the flashlight is on
const MURK_FLASHLIGHT_SKIP_CHANCE := 0.3   # chance it doesn't show up at all when the countdown ends
var flashlight_on := false
const MURK_LAYER_BOOST := 0.35   # how much lighter Murk's layer is than the room (0 = same, 1 = fully bright)

# WHISK

@export var whisk_jumpscare_texture: TextureRect
@export var whisk_jumpscare_sound: AudioStreamPlayer

@export var mimic_jumpscare_texture: TextureRect
@export var mimic_jumpscare_sound: AudioStreamPlayer

# STILL

@export var still_jumpscare_sound: AudioStreamPlayer
var still_flashing := false
const STILL_SCRIPT = preload("res://scripts/still.gd")
const STILL_MIN_SPAWN_DISTANCE := 250.0
var still_instance = null
var still_countdown := -1.0
const STILL_PATH_RANGE := Vector2(0.3, 0.7)   # only this fraction of the path is used (0 = start, 1 = end)
const STILL_BOUNDS_MARGIN := 120.0            # keep this far inside the room's camera bounds
const STILL_BREAK_LIGHTS := true
const STILL_BREAK_RADIUS := 0.0    # 0 = every lamp in the room; otherwise only lamps within this many px
const STILL_BREAK_SPREAD := 0.8    # seconds the breaking takes to spread across all lamps
const STILL_SPAWN_RANGE_FACTOR := 0.5   # spawn within this fraction of its detection range

# LAMP (boss)

const LAMP_VAPORIZE = preload("res://scripts/lamp/lamp_vaporize.gd")
@export var lamp_jumpscare_sound: AudioStream = preload("res://raw_assets/audio/sfx/entities/lamp/vaporize.wav")

@export var lit_color := Color(1, 1, 1)                  # room with all lamps working
@export var broken_color := Color(0.04, 0.04, 0.07)      # every lamp destroyed
@export var dark_room_color := Color(0.04, 0.04, 0.07)   # "Dark" event rooms
# ---------- ROOM GENERATION ----------
@export var start_room: PackedScene                 # room 000, always the same
@export var waiting_room: PackedScene
@export var room_scenes: Array[PackedScene] = []    # pool of random rooms
@export var container_scenes: Array[PackedScene] = []   # NEW: container variants (drawer, chest...)
@export var closet_scenes: Array[PackedScene] = []
# Remembers which room scene belongs to which room number, e.g. { 1: room_a, 2: room_c }
var room_layout := {}
var path_cache := {}     # remembers each room scene's Whisk path points
var lamp_cache := {}     # each room scene's lamp positions (relative to the room)
var current_instance = null
var is_transitioning = false
var base_zoom := Vector2.ONE    # the camera's normal zoom; a room can ask for another one with "camera_zoom"
var entity_instance = null      # null until Whisk's event starts

const ENTITY_SCENE = preload("res://whisk.tscn")
# Distance between room origins. Make it a bit bigger than your widest room.
const ROOM_SPACING := 3000.0

const DEATH_SCREEN = preload("res://scenes/death_screen.tscn")
@export var main_menu_path := "res://main_menu.tscn"   # change this to your menu scene's path

func get_room_offset(index: int) -> Vector2:
	return Vector2(index * ROOM_SPACING, 0)

func _ready():
	whisk_jumpscare_texture = jumpscare_idle
	whisk_jumpscare_sound = jumpscare_sound
	process_mode = Node.PROCESS_MODE_ALWAYS
	$JumpscareOverlay.process_mode = Node.PROCESS_MODE_ALWAYS
	$JumpscareOverlay/WhiskScare.process_mode = Node.PROCESS_MODE_ALWAYS
	$JumpscareOverlay/WhiskIdle.process_mode = Node.PROCESS_MODE_ALWAYS
	$JumpscareOverlay/WhiskJumpscareSound.process_mode = Node.PROCESS_MODE_ALWAYS
	fade_rect.modulate.a = 0.0
	base_zoom = camera.zoom
	jumpscare_idle.visible = false
	# remember how the jumpscare visuals start, so they can be put back after each use
	murk_scare_base_scale = murk_scare.scale
	murk_scare_base_pos = murk_scare.position
	whisk_scare_base_scale = jumpscare_scare.scale
	jumpscare_bg_base_color = jumpscare_background.color
	get_out.visible = false
	get_out.modulate.a = 1.0
	gameManager.door_opened.connect(on_door_opened)
	gameManager.entity_started.connect(spawn_entity)
	gameManager.light_broken.connect(_on_light_broken_dark)
	gameManager.fake_door_opened.connect(func(): gameManager.damage_player(60, "Mimic", true))
	gameManager.jumpscare_requested.connect(trigger_jumpscare)
	gameManager.flashlight_toggled.connect(func(on: bool): flashlight_on = on)
	if start_room == null or room_scenes.is_empty():
		return
	if not MURK_DURING_ENTITY and gameManager.entity_active:
		return      # Murk waits until Whisk's rush is over
	load_room(0, "SpawnLeft")

func ambient_sound(index):
	pass

# ---------- ROOM GENERATION ALGORITHM ----------

# Picks randomly the FIRST time an index is reached, then always returns the same room
func get_room_scene(index: int) -> PackedScene:
	if test_room != null and index == test_room_index:
		return test_room
	if index == 0:
		return start_room
	if index == 0:
		return start_room
	if index == 1:
		return waiting_room
	if not room_layout.has(index):
		room_layout[index] = pick_new_room(index)
	return room_layout[index]

# Returns the world position of every lamp in ANY room, even one that isn't loaded
func get_lamp_positions(index: int) -> PackedVector2Array:
	var scene = get_room_scene(index)
	if not lamp_cache.has(scene):
		var points := PackedVector2Array()
		var temp = scene.instantiate()   # temporary copy, never added to the game
		var lights_node = temp.get_node_or_null("Lights")
		if lights_node:
			for light in lights_node.find_children("*", "PointLight2D", true, false):
				# add up the positions of every parent between the light and the room root
				var t: Transform2D = light.transform
				var p = light.get_parent()
				while p != null and p != temp:
					t = p.transform * t
					p = p.get_parent()
				points.append(t.origin)
		temp.free()
		lamp_cache[scene] = points

	var offset = get_room_offset(index)
	var result := PackedVector2Array()
	for p in lamp_cache[scene]:
		result.append(p + offset)
	return result

# Random room, but never the same one twice in a row
func pick_new_room(index: int) -> PackedScene:
	var previous = room_layout.get(index - 1)   # null if there isn't one
	var choice = room_scenes.pick_random()
	if room_scenes.size() > 1:
		while choice == previous:
			choice = room_scenes.pick_random()
	return choice

# Swaps the current room for a new one
func load_room(index: int, spawn_name: String):
	if is_transitioning:
		return
	is_transitioning = true
	camera.position_smoothing_enabled = false
	if not gameManager.current_room_index == 0:
		await fade_out()

	if is_instance_valid(entity_instance):
		entity_instance.set_loaded_room(-1)
		remove_murk()
		murk_countdown = -1.0
	if current_instance:
		current_instance.queue_free()
	current_instance = get_room_scene(index).instantiate()
	current_instance.position = get_room_offset(index)   # NEW: place the room in the world
	add_child(current_instance)
	spawn_furniture(index)   # NEW
	var spawn = find_spawn(index, spawn_name)
	if spawn:
		player.global_position = spawn.global_position
	camera.zoom = current_instance.camera_zoom if "camera_zoom" in current_instance else base_zoom
	var bounds = current_instance.get_node_or_null("CameraBounds")
	if bounds:
		var top_left = bounds.get_node("TopLeft").global_position
		var bottom_right = bounds.get_node("BotRight").global_position
		camera.limit_left   = int(top_left.x)
		camera.limit_top    = int(top_left.y)
		camera.limit_right  = int(bottom_right.x)
		camera.limit_bottom = int(bottom_right.y)

	if is_boss_room():
		clear_entities_for_boss(index)
	# may start Whisk's event (which creates Whisk through the signal)
	gameManager.on_room_changed(gameManager.current_room_index)
	update_darkness(gameManager.current_room_index, true)
	schedule_murk()
	schedule_still()
	# tell Whisk which room is on screen; it shows itself if it's in that room
	if is_instance_valid(entity_instance):
		entity_instance.set_loaded_room(gameManager.current_room_index)

	await fade_in()
	camera.position_smoothing_enabled = true
	is_transitioning = false

# Boss rooms have "const IS_BOSS_ROOM := true" in their script
func is_boss_room() -> bool:
	return is_instance_valid(current_instance) and "IS_BOSS_ROOM" in current_instance

# Whisk, Murk, Still and "Dark" never happen in a boss room
func clear_entities_for_boss(index: int):
	if index < gameManager.events.size():
		gameManager.events[index] = ""
	remove_murk()
	murk_countdown = -1.0
	if is_instance_valid(entity_instance):
		entity_instance.queue_free()
		entity_instance = null
	if gameManager.entity_active:
		gameManager.end_entity_event()

# NEW: builds this room's containers from the saved registry
func spawn_furniture(index: int):
	var slots_node = current_instance.get_node_or_null("FurnitureSlots")
	if slots_node == null or slots_node.get_child_count() == 0:
		return

	# describe every marker; the index in this list is the slot number
	var slots := []
	for s in slots_node.get_children():
		var min_room = s.get("min_room")
		var allowed = s.get("allowed")
		if allowed == null:
			allowed = 0   # BOTH
		slots.append({
			"name": str(s.name),
			"available": min_room == null or index >= min_room,
			"allows_closet": allowed != 2,      # not CONTAINER_ONLY
			"allows_container": allowed != 1,   # not CLOSET_ONLY
		})

	var closet_layouts = current_instance.get("closet_layouts")
	var container_layouts = current_instance.get("container_layouts")
	if closet_layouts == null: closet_layouts = []
	if container_layouts == null: container_layouts = []

	var saved = gameManager.get_room_furniture(index, slots, closet_layouts, container_layouts,
		closet_scenes.size(), container_scenes.size())

	for slot_name in saved["closets"]:
		if closet_scenes.is_empty():
			break
		var marker = slots_node.get_node(slot_name)
		var closet = closet_scenes[saved["closets"][slot_name]["variant"]].instantiate()
		current_instance.add_child(closet)
		closet.global_position = marker.global_position
		if closet.has_method("place_prompt"):
			closet.place_prompt()
		_clear_replaced(marker)

	for slot_name in saved["containers"]:
		if container_scenes.is_empty():
			break
		var data = saved["containers"][slot_name]
		var marker = slots_node.get_node(slot_name)
		var container = container_scenes[data["variant"]].instantiate()
		current_instance.add_child(container)
		container.global_position = marker.global_position
		container.setup(index, slot_name)
		_clear_replaced(marker)

# deletes whatever a slot replaces (a painting marker, for example)
func _clear_replaced(marker: Node):
	var replaces = marker.get("replaces")
	if replaces:
		for path in replaces:
			var node = marker.get_node_or_null(path)
			if node:
				node.hide()
				node.queue_free()
# Coming back from the right? Spawn at the door on the path the player committed to.
func find_spawn(index: int, spawn_name: String) -> Node2D:
	if spawn_name == "SpawnRight" and gameManager.fork_choice.has(index):
		var variant = "SpawnRight" + gameManager.fork_choice[index].capitalize()
		var marker = current_instance.get_node_or_null(variant)
		if marker:
			return marker
	return current_instance.get_node_or_null(spawn_name)

# Called by gameManager.door_opened (emitted from door.gd)
func on_door_opened(direction: String):
	if is_transitioning:
		return
	player.sfx_door_open.play()
	var new_index = gameManager.current_room_index
	if direction == "right":
		new_index += 1
	else:
		new_index -= 1
	if new_index < 0:
		return   # no room before room 0

	# update the index BEFORE loading, so the new doors' labels are correct
	gameManager.current_room_index = new_index

	# came through a right door -> appear on the left side of the new room
	var spawn_name = "SpawnLeft" if direction == "right" else "SpawnRight"
	load_room(new_index, spawn_name)

# ---------- WHISK CODE ----------

func spawn_entity():
	if is_instance_valid(entity_instance):
		return
	entity_instance = ENTITY_SCENE.instantiate()
	$EntityLayer.add_child(entity_instance)
	entity_instance.path_provider = get_entity_path
	entity_instance.lamp_provider = get_lamp_positions
	entity_instance.caught_player.connect(func(): gameManager.damage_player(gameManager.LETHAL_DAMAGE, "Whisk", true))
	entity_instance.begin()

# Returns the path points of ANY room, even one that isn't loaded
# Reads the baked points of a Path2D (empty if the node doesn't exist)
func read_path(path: Path2D) -> PackedVector2Array:
	var points := PackedVector2Array()
	if path:
		for p in path.curve.get_baked_points():
			points.append(path.transform * p)
	return points

func get_entity_path(index: int) -> PackedVector2Array:
	var scene = get_room_scene(index)

	# read every variant of this room's path once and remember them
	if not path_cache.has(scene):
		var temp = scene.instantiate()   # temporary copy, never added to the game
		path_cache[scene] = {
			"main": read_path(temp.get_node_or_null("EntityPath")),
			"up": read_path(temp.get_node_or_null("EntityPathUp")),
			"down": read_path(temp.get_node_or_null("EntityPathDown")),
		}
		temp.free()

	# the branch Whisk takes; rooms without a fork fall back to the normal path
	var variants = path_cache[scene]
	var branch = gameManager.get_whisk_branch(index)
	#print("room ", index, " branch ", branch, " points: ", variants[branch].size(), " main: ", variants["main"].size())
	var chosen: PackedVector2Array = variants[branch]
	if chosen.is_empty():
		chosen = variants["main"]

	var offset = get_room_offset(index)
	var result := PackedVector2Array()
	for p in chosen:
		result.append(p + offset)
	return result

# ---------- STASH CODE ----------

# Flashes the "get out" image for a moment
# p = how far into the warning we are (0.0 - 1.0)
func flash_get_out(p: float):
	flash_id += 1
	var my_id = flash_id
	var f = get_out
	var calm = gameManager.reduce_flashing 
	f.pivot_offset = f.size / 2.0   # so it scales from the center
	var duration = lerp(0.05, 0.1, p) * randf_range(0.7, 1.0)
	var s = lerp(1.0, 1.35, p)
	var alpha = lerp(0.45, 1.0, p)
	var tint = Color.WHITE

	if calm:
		# one soft, steady flash
		duration = 0.25
		alpha = lerp(0.25, 0.8, p)
		f.position = Vector2.ZERO
		f.flip_h = false
	else:
		s *= randf_range(0.95, 1.08)
		f.position = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * lerp(0.0, 40.0, p)
		f.flip_h = randf() < p * 0.5
		tint = Color.WHITE.lerp(Color(1.0, 0.0, 0.0, 1.0), p * randf())
		dim_spike = 0.3 * p          # the room darkens for the length of the flash
		_apply_dim(stash_dim)

	f.scale = Vector2(s, s)
	f.modulate = Color(tint.r, tint.g, tint.b, alpha)
	f.visible = true

	await get_tree().create_timer(duration).timeout
	if my_id == flash_id:            # a newer flash may have taken over
		f.visible = false
		dim_spike = 0.0
		_apply_dim(stash_dim)

func hide_get_out():
	flash_id += 1
	var f = get_out
	f.visible = false
	f.position = Vector2.ZERO
	f.scale = Vector2.ONE
	f.flip_h = false
	f.modulate = Color.WHITE
	dim_spike = 0.0
	_apply_dim(stash_dim)

# Called every frame by a Stash closet while the player hides
func set_stash_dim(amount: float):
	if dim_tween:
		dim_tween.kill()
	_apply_dim(amount)

func _apply_dim(amount: float):
	stash_dim = clamp(amount, 0.0, 1.0)
	var total = clamp(stash_dim + dim_spike, 0.0, 1.0)
	var c = base_darkness_color.lerp(Color.BLACK, total)
	darkness.color = c
	murk_darkness.color = murk_layer_color(c)

# Smoothly brings the light back (when the player leaves or is thrown out)
func fade_stash_dim_to(target: float, time: float):
	if dim_tween:
		dim_tween.kill()
	dim_tween = create_tween()
	dim_tween.tween_method(_apply_dim, stash_dim, target, time)

# ---------- JUMPSCARE ----------

func trigger_jumpscare(killer: String):
	set_stash_dim(0.0)
	# the damage was already applied by gameManager.damage_player(), so hp tells us what this hit means
	var lethal = gameManager.hp <= 0

	if lethal:
		if is_dying:
			return   # already caught by something else
		is_dying = true
		gameManager.is_dying = true
		is_transitioning = true
		murk_countdown = -1.0
		remove_murk()
		gameManager.reset_items()
		player.set_physics_process(false)
	else:
		if is_dying or jumpscare_busy:
			return   # a death or another jumpscare is already playing
		jumpscare_busy = true

	if not gameManager.jumpscares_disabled:
		# use this entity's own jumpscare image and sound
		match killer:
			"Murk":
				jumpscare_sound = murk_jumpscare_sound
			"Whisk":
				jumpscare_sound = whisk_jumpscare_sound
			
		get_tree().paused = true
		await play_jumpscare(killer)
		get_tree().paused = false

	# you survived this one: clean up and carry on playing
	if not lethal:
		_after_survived_jumpscare(killer)
		return

	var screen = DEATH_SCREEN.instantiate()
	add_child(screen)
	screen.show_death(killer, gameManager.max_room_reached)
	var choice = await screen.choice_made

	fade_rect.visible = true
	fade_rect.modulate.a = 1.0
	screen.queue_free()

	if is_instance_valid(entity_instance):
		entity_instance.queue_free()
		entity_instance = null
	# FIX: freeze the old room before is_dying is reset. It isn't freed until the end of the frame,
	# so whatever killed you got one more tick and killed you again right after the restart.
	if is_instance_valid(current_instance):
		current_instance.process_mode = Node.PROCESS_MODE_DISABLED
	gameManager.reset_run()
	room_layout.clear()

	match choice:
		"play_again":
			player.set_physics_process(true)
			is_dying = false
			is_transitioning = false
			restart_game()
		"main_menu":
			get_tree().change_scene_to_file(main_menu_path)
		"quit":
			get_tree().quit()

# After a jumpscare that didn't kill: hide its visuals, remove Murk, and let the game go on
func _after_survived_jumpscare(killer: String):
	reset_jumpscare_visuals()
	if killer == "Murk":
		remove_murk()
		if is_room_murky(gameManager.current_room_index):
			murk_countdown = randf_range(MURK_REPEAT_DELAY.x, MURK_REPEAT_DELAY.y)
		else:
			murk_countdown = -1.0
	jumpscare_busy = false

# Puts every jumpscare image back the way it started (used after surviving one, and on restart)
func reset_jumpscare_visuals():
	jumpscare_background.visible = false
	jumpscare_background.modulate.a = 1.0
	jumpscare_background.color = jumpscare_bg_base_color
	jumpscare_idle.visible = false
	jumpscare_idle.scale = Vector2(0.5, 0.5)
	jumpscare_scare.visible = false
	jumpscare_scare.scale = whisk_scare_base_scale
	murk_scare.visible = false
	murk_scare.scale = murk_scare_base_scale
	murk_scare.position = murk_scare_base_pos

func play_jumpscare(killer: String):
	if gameManager.jumpscares_disabled:
		return
	match killer:
		"Whisk":
			jumpscare_idle.scale = Vector2(0.5, 0.5)
			jumpscare_background.visible = true
			await get_tree().create_timer(1).timeout
			jumpscare_idle.visible = true
			await get_tree().create_timer(2).timeout
			jumpscare_idle.scale = Vector2(1.0, 1.0)
			await get_tree().create_timer(2).timeout
			jumpscare_idle.visible = false
			jumpscare_scare.visible = true
			print(jumpscare_sound)
			jumpscare_sound.play()

			var scare_tween = create_tween()
			scare_tween.set_parallel(true)
			scare_tween.tween_property(jumpscare_scare, "scale", Vector2(100.0, 100.0), 0.3)
			await scare_tween.finished
			jumpscare_scare.visible = false
			if !gameManager.reduce_flashing:
				while jumpscare_sound.playing:
					var wait = randf_range(0.01,0.04)
					jumpscare_background.color = Color(0.703, 0.62, 0.62, 1.0)
					await get_tree().create_timer(wait).timeout
					jumpscare_background.color = Color(0.0, 0.0, 0.0, 1.0)
					await get_tree().create_timer(wait).timeout
		"Murk":
			remove_murk()
			jumpscare_background.visible = true
			jumpscare_background.modulate.a = 1.0
			murk_scare.modulate.a = 1.0
			var murk_scare_start_pos = $JumpscareOverlay/MurkScare.position
			jumpscare_sound.play()
			$JumpscareOverlay/MurkScare.visible = true
			var grow = create_tween()
			grow.tween_property($JumpscareOverlay/MurkScare, "scale", Vector2(35.0,35.0), 0.5)
			var shake = create_tween()
			for i in 12:
				var offset = Vector2(randf_range(-15, 15), randf_range(-15, 15))
				shake.tween_property($JumpscareOverlay/MurkScare, "position", murk_scare_start_pos + offset, 0.02)
			shake.tween_property($JumpscareOverlay/MurkScare, "position", murk_scare_start_pos, 0.02)
			await grow.finished
			
			# fade out instead of vanishing
			var fade = create_tween()
			fade.set_parallel(true)
			fade.tween_property(murk_scare, "modulate:a", 0.0, 0.8)
			if gameManager.hp > 0:
				# you survived: the black background fades too, so the game fades back in
				fade.tween_property(jumpscare_background, "modulate:a", 0.0, 0.8)
			await fade.finished
			murk_scare.visible = false
		"Still":
			await play_still_jumpscare()
		"Mimic":
			mimic_jumpscare_sound.play()
			await mimic_jumpscare_sound.finished
		"Lamp":
			await play_lamp_jumpscare()

# Works out how dark a room should be
func get_darkness_color(index: int) -> Color:
	# boss rooms choose their own darkness
	if index == gameManager.current_room_index and is_boss_room():
		return current_instance.room_darkness
	if gameManager.get_event(index) == "Dark":
		return dark_room_color

	var total = get_lamp_positions(index).size()
	if total == 0:
		return lit_color

	var broken = gameManager.broken_lights.get(index, {}).size()
	var working = 1.0 - float(broken) / total      # 1.0 = all lamps fine, 0.0 = all broken
	return broken_color.lerp(lit_color, working)

# instant = true while the screen is black, false for a smooth change
func update_darkness(index: int, instant: bool):
	base_darkness_color = get_darkness_color(index)
	var target = base_darkness_color.lerp(Color.BLACK, stash_dim)
	if instant:
		darkness.color = target
		murk_darkness.color = murk_layer_color(target)
		return
	var tween = create_tween()
	tween.tween_property(darkness, "color", target, 0.2)
	tween.parallel().tween_property(murk_darkness, "color", murk_layer_color(target), 0.2)

# a lamp broke in the room you're standing in: get a bit darker
func _on_light_broken_dark(room: int, _lamp_id: int):
	if room == gameManager.current_room_index:
		update_darkness(room, false)
		if murk_countdown < 0.0 and not is_instance_valid(murk_instance) \
				and not is_transitioning and not is_dying:
			_roll_murk()
# ---------- MURK ----------

# Dark event rooms, or rooms whose lamps are mostly broken
func is_room_murky(index: int) -> bool:
	if gameManager.get_event(index) == "Dark":
		return true
	var total = get_lamp_positions(index).size()
	if total == 0:
		return false
	var broken = gameManager.broken_lights.get(index, {}).size()
	return float(broken) / total >= MURK_BROKEN_THRESHOLD

# Called when a room finishes loading
func schedule_murk():
	murk_rolled = false
	murk_countdown = -1.0
	_roll_murk()

# Rolls once per room visit, if the room is murky
func _roll_murk():
	if murk_rolled or not is_room_murky(gameManager.current_room_index):
		return
	murk_rolled = true
	if randf() < murk_chance:
		murk_countdown = randf_range(MURK_FIRST_DELAY.x, MURK_FIRST_DELAY.y)

func _process(delta):
	_process_still(delta)
	if murk_countdown < 0.0 or is_transitioning or is_dying or get_tree().paused:
		return
	if not MURK_DURING_ENTITY and gameManager.entity_active:
		return
	if is_instance_valid(murk_instance):
		return   # one at a time

	murk_countdown -= delta * (MURK_FLASHLIGHT_SLOWDOWN if flashlight_on else 1.0)
	if murk_countdown <= 0.0:
		if flashlight_on and randf() < MURK_FLASHLIGHT_SKIP_CHANCE:
			# scared off before it even appeared: try again later
			murk_countdown = randf_range(MURK_REPEAT_DELAY.x, MURK_REPEAT_DELAY.y)
		else:
			spawn_murk()

func spawn_murk():
	murk_countdown = -1.0
	murk_instance = MURK_SCENE.instantiate()
	$MurkLayer.add_child(murk_instance)
	murk_instance.attacked.connect(func(): gameManager.damage_player(gameManager.MURK_DAMAGE, "Murk", true))
	murk_instance.killed.connect(_on_murk_killed)

func _on_murk_killed():
	murk_instance = null
	# still murky: another one will come eventually
	if is_room_murky(gameManager.current_room_index):
		murk_countdown = randf_range(MURK_REPEAT_DELAY.x, MURK_REPEAT_DELAY.y)

func remove_murk():
	if is_instance_valid(murk_instance):
		murk_instance.queue_free()
	murk_instance = null

func murk_layer_color(c: Color) -> Color:
	return c.lerp(Color.WHITE, MURK_LAYER_BOOST)

# ---------- STILL ----------

func schedule_still():
	still_countdown = -1.0
	if gameManager.roll_still(gameManager.current_room_index):
		still_countdown = randf_range(gameManager.STILL_SPAWN_DELAY.x, gameManager.STILL_SPAWN_DELAY.y)
	print("schedule_still -> countdown=", still_countdown)

func _process_still(delta):
	if still_countdown < 0.0 or is_transitioning or is_dying or get_tree().paused:
		return
	still_countdown -= delta
	if still_countdown <= 0.0:
		spawn_still()

func spawn_still():
	print("spawn_still called")
	still_countdown = -1.0
	if is_instance_valid(still_instance) or current_instance == null:
		return

	# where is the player relative to the closets right now?
	var trap = null
	var hiding_in = null
	for c in current_instance.get_children():
		if not ("hidden_here" in c and "player_inside" in c):
			continue   # not a closet
		if c.hidden_here:
			hiding_in = c
		elif c.player_inside:
			trap = c

	still_instance = STILL_SCRIPT.new()
	current_instance.add_child(still_instance)
	still_instance.global_position = pick_still_position(gameManager.current_room_index)
	gameManager.still_active = true
	gameManager.still_trap_closet = trap               # entering it = instant death
	gameManager.still_exit_punish = hiding_in != null  # leaving it = big damage
	print("Still spawned at ", still_instance.global_position, " player at ", player.global_position)
	if STILL_BREAK_LIGHTS:
		break_still_lights(still_instance.global_position)

func pick_still_position(index: int) -> Vector2:
	var all := PackedVector2Array()
	var markers = current_instance.get_node_or_null("StillSpawns")
	if markers:
		for m in markers.get_children():
			if m is Node2D:
				all.append(m.global_position)
	if all.is_empty():
		var path := get_entity_path(index)
		if not path.is_empty():
			var from := int(path.size() * STILL_PATH_RANGE.x)
			var to := maxi(int(path.size() * STILL_PATH_RANGE.y), from + 1)
			all = path.slice(from, to)
	if all.is_empty():
		return player.global_position + Vector2(300, -80)

	var inside := Rect2()
	var has_bounds := false
	var bounds = current_instance.get_node_or_null("CameraBounds")
	if bounds:
		var tl: Vector2 = bounds.get_node("TopLeft").global_position
		var br: Vector2 = bounds.get_node("BotRight").global_position
		inside = Rect2(tl, br - tl).grow(-STILL_BOUNDS_MARGIN)
		has_bounds = true

	var max_dist = gameManager.STILL_RANGE * STILL_SPAWN_RANGE_FACTOR
	var good := PackedVector2Array()
	for p in all:
		if has_bounds and not inside.has_point(p):
			continue
		var d = p.distance_to(player.global_position)
		if d < STILL_MIN_SPAWN_DISTANCE or d > max_dist:
			continue
		good.append(p)
	if not good.is_empty():
		return good[randi() % good.size()]

	# nothing qualified: take the candidate closest to the player so it still lands as near as possible
	var best: Vector2 = all[0]
	for p in all:
		if p.distance_to(player.global_position) < best.distance_to(player.global_position):
			best = p
	return best

# breaks the room's lamps one by one, nearest to the Still first
func break_still_lights(origin: Vector2):
	var room = gameManager.current_room_index
	var lamps = get_lamp_positions(room)
	var order := []
	for i in lamps.size():
		var d = lamps[i].distance_to(origin)
		if STILL_BREAK_RADIUS > 0.0 and d > STILL_BREAK_RADIUS:
			continue
		if gameManager.is_light_broken(room, i):
			continue
		order.append({"id": i, "d": d})
	order.sort_custom(func(a, b): return a["d"] < b["d"])

	var wait = STILL_BREAK_SPREAD / maxf(order.size(), 1.0)
	for entry in order:
		# stop if the player left the room or died while this was spreading
		if gameManager.current_room_index != room or is_dying:
			return
		gameManager.break_light(room, entry["id"])
		await get_tree().create_timer(wait).timeout

func play_still_jumpscare():
	var vp := get_viewport_rect().size
	var start_pos := vp / 2.0
	var start_scale := 1.0
	if is_instance_valid(still_instance):
		# start exactly where the real Still is on screen, at the size it appears
		var ct := get_viewport().get_canvas_transform()
		start_pos = ct * still_instance.global_position
		start_scale = ct.get_scale().x
		still_instance.visible = false

	jumpscare_background.visible = true
	jumpscare_background.modulate.a = 1.0
	jumpscare_background.color = Color.BLACK

	var scare = STILL_SCRIPT.new()
	scare.scare_mode = true
	jumpscare_overlay.add_child(scare)           # added last, so it draws above the background
	scare.position = start_pos
	scare.scale = Vector2.ONE * start_scale

	if still_jumpscare_sound:
		still_jumpscare_sound.play()
	still_flashing = true
	if not gameManager.reduce_flashing:
		_still_flash_loop()                      # runs alongside the animation

	await scare.run_jumpscare(still_jumpscare_sound)

	still_flashing = false
	scare.queue_free()
	jumpscare_background.color = Color.BLACK

func _still_flash_loop():
	var colors := [Color(0.85, 0.0, 0.0), Color(1.0, 0.9, 0.9), Color.BLACK, Color(0.45, 0.0, 0.0)]
	while still_flashing:
		jumpscare_background.color = colors[randi() % colors.size()]
		await get_tree().create_timer(randf_range(0.01, 0.04)).timeout
	jumpscare_background.color = Color.BLACK

# ---------- LAMP ----------

# The player turns to ash and the screen goes white. The white stays until the death screen covers it.
func play_lamp_jumpscare():
	var speaker := AudioStreamPlayer.new()
	speaker.stream = lamp_jumpscare_sound
	speaker.volume_db = -10.0
	jumpscare_overlay.add_child(speaker)
	speaker.finished.connect(speaker.queue_free)
	var ash = LAMP_VAPORIZE.new()
	jumpscare_overlay.add_child(ash)
	ash.setup(player.sprite)
	await ash.run(speaker)
	jumpscare_background.color = Color.WHITE
	jumpscare_background.modulate.a = 1.0
	jumpscare_background.visible = true
	ash.queue_free()

# ---------- FADES ----------

func fade_out() -> void:
	fade_rect.visible = true
	var tween = create_tween()
	tween.tween_property(fade_rect, "modulate:a", 1.0, 0.5)
	await tween.finished

func fade_in() -> void:
	var tween = create_tween()
	tween.tween_property(fade_rect, "modulate:a", 0.0, 0.5)
	await tween.finished
	fade_rect.visible = false

func restart_game():
	# unpause in case anything left the tree paused
	get_tree().paused = false
	set_stash_dim(0.0)
	player.cancel_stun()
	# clear the transition lock, otherwise load_room() returns immediately
	is_transitioning = false
	flashlight_on = false
	# hide the jumpscare visuals
	reset_jumpscare_visuals()
	jumpscare_busy = false
	# reset game data
	gameManager.current_room_index = 0
	gameManager.entity_room_index = -3
	gameManager.entity_active = false
	gameManager.reset_items()   # once the item system is in
	# reset the player
	player.reset_crouch()
	player.set_hidden(false)
	player.set_physics_process(true)
	player.velocity = Vector2.ZERO
	player.reset_inventory()
	# load the first room (fades in from black)
	load_room(0, "SpawnLeft")   # CHANGED: get_template_for_room no longer exists
