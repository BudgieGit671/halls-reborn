extends Node2D
# THE LAMP'S ROOM: a vertical stealth fight.
# Pull the 3 plugs to shut the Lamp down. Each plug adds a modifier. See lamp.gd for the boss.
#
# Editing the level:
#   Platforms    lamp_platform.tscn instances, change `width`
#   Rails        Line2D nodes, the Lamp rides on them
#   PlugSpots    markers. One plug per group (Low / Mid / High), picked at random every run
#   Covers       places to hide behind

# world.gd looks for this: it keeps the other entities out of the room
const IS_BOSS_ROOM := true

@export var modifiers: Array[Script] = []
@export var normal_darkness := Color(0.38, 0.38, 0.43)
@export var camera_zoom := Vector2(1.15, 1.15)   # read by world.gd. Normal rooms use 1.5, lower = you see more
@export var laugh_exposes := 4.0           # a laughing minion gives you away: covers don't work for this long
@export var seen_hide_delay := 0.7         # red light saw you hiding: the cover only works after this long
@export var effects_volume_db := -10.0     # added to every sound of this level (lamp, plugs, minions, alarm)
@export var start_delay := 3.0             # seconds before the Lamp wakes up

const CABLE_COLORS := [Color("d8452f"), Color("e0b030"), Color("4f9fd0")]
const PLUG := preload("res://scenes/lamp/lamp_plug.tscn")
const EXIT_LIGHT := 0.8                    # how strong the light from the next room gets
const CAMP_RADIUS := 330.0                 # moving further than this counts as leaving

var room_darkness := Color(0.38, 0.38, 0.43)   # read by world.gd
var room_index := 0
var player = null
var plugs := []
var active_modifiers := []
var plugs_pulled := 0
var beaten := false
var started := false

# how long the player has been staying in the same place (used by the minions)
var camp_seconds := 0.0
var camp_anchor := Vector2.ZERO
var camp_floor = null
var exposed_left := 0.0
var current_cover = null
var hide_left := 0.0

@onready var lamp = $Lamp
@onready var rails = $Rails
@onready var alarm: AudioStreamPlayer = $Alarm
@onready var blast: AudioStreamPlayer = $Blast
@onready var next_door = $"Next Door"
@onready var prev_door = $"Prev Door"

func _ready():
	room_index = gameManager.current_room_index
	room_darkness = normal_darkness
	player = get_tree().get_first_node_in_group("player")
	for node in [lamp, alarm, blast, $DoorSound]:
		apply_volume(node)
	lamp.room = self
	lamp.player = player
	$ExitLight.energy = 0.0
	for closet in $Closets.get_children():
		closet.place_prompt()
		closet.stash_enabled = false      # hide as long as you want, the minions replace Stash here
	if gameManager.lamp_beaten.has(room_index):
		_restore_beaten()
		return
	_spawn_plugs()
	next_door.lock()
	prev_door.lock()
	_start_fight()

func _start_fight():
	# wait until the room has faded in
	var world = get_tree().current_scene
	while is_inside_tree() and world.get("is_transitioning") == true:
		await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().create_timer(start_delay, false).timeout
	if is_inside_tree() and not gameManager.is_dying:
		started = true
		lamp.start()

# makes a node's sounds, and those of its children, quieter by effects_volume_db
func apply_volume(node: Node):
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D:
		node.volume_db += effects_volume_db
	for child in node.get_children():
		apply_volume(child)

# ---------- PLUGS ----------

func _spawn_plugs():
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([gameManager.run_seed, room_index, "lamp_plugs"])
	var i := 0
	for group in $PlugSpots.get_children():
		var options := group.get_children()
		var spot: Marker2D = options[rng.randi() % options.size()]
		var plug = PLUG.instantiate()
		$Plugs.add_child(plug)
		apply_volume(plug)
		plug.position = group.transform * spot.position
		plug.player = player
		plug.setup(self, CABLE_COLORS[i % CABLE_COLORS.size()], $PowerBox.position + Vector2(-40 + 40 * i, 50))
		plug.pulled.connect(_on_plug_pulled)
		plug.noise.connect(make_noise)
		plugs.append(plug)
		i += 1

func _on_plug_pulled(plug):
	plugs_pulled += 1
	if plugs_pulled >= plugs.size():
		_win()
		return
	var index := plugs_pulled - 1
	if index < modifiers.size() and modifiers[index] != null:
		var modifier = modifiers[index].new()
		modifier.room = self
		add_child(modifier)
		active_modifiers.append(modifier)
		modifier.start()
	lamp.hunt(plug.position)

func is_pulling() -> bool:
	for plug in plugs:
		if plug.holding:
			return true
	return false

# ---------- SHARED WITH THE LAMP AND THE MODIFIERS ----------

func make_noise(pos: Vector2):
	if started and not beaten:
		lamp.hear(pos)

# a minion laughed at the player
func give_away(pos: Vector2):
	# the same "get out" flash as Stash: this cover doesn't hide you anymore
	var world = get_tree().current_scene
	if is_player_covered() and world.has_method("flash_get_out"):
		world.flash_get_out(0.6)
	exposed_left = laugh_exposes
	# FIX: start counting again after every laugh, for all the minions. Before, the counter kept
	# going, so the next minion that saw you laughed right away. It starts below zero because the
	# full camp_time should only begin once covers work again.
	camp_seconds = -laugh_exposes
	make_noise(pos)

# in a closet, or behind a cover
func is_player_hidden() -> bool:
	return player.is_hiding or is_player_covered()

func is_player_covered() -> bool:
	return exposed_left <= 0.0 and hide_left <= 0.0 and current_cover != null and _cover_at_player() == current_cover

func _cover_at_player():
	var p := to_local(player.global_position)
	for cover in $Covers.get_children():
		if cover.covers(p):
			return cover
	return null

func set_darkness(color: Color):
	room_darkness = color
	var world = get_tree().current_scene
	if world.has_method("update_darkness"):
		world.update_darkness(room_index, false)

# places on top of the platforms where a minion can land
func get_minion_spots() -> Array:
	var spots := []
	for p in $Platforms.get_children():
		var n := maxi(1, int(p.width / 220.0))
		for i in n:
			spots.append(p.position + Vector2(((i + 0.5) / n - 0.5) * p.width, -20))
	for x in range(-2000, 2001, 400):
		spots.append(Vector2(x, -20))
	return spots

func _physics_process(delta):
	if player == null or beaten:
		return
	exposed_left = maxf(exposed_left - delta, 0.0)
	# hiding right in front of the red light takes a moment: break its line of sight first
	hide_left = maxf(hide_left - delta, 0.0)
	var cover_now = _cover_at_player()
	if cover_now != current_cover:
		current_cover = cover_now
		hide_left = seen_hide_delay if lamp.state == lamp.State.AGGRO and lamp.unseen_time < 0.4 else 0.0
	# a darker player behind a see-through object = the cover is working
	var hiding_behind = current_cover if is_player_covered() else null
	player.sprite.self_modulate = Color(0.45, 0.45, 0.5) if hiding_behind else Color.WHITE
	for cover in $Covers.get_children():
		cover.show_hiding(cover == hiding_behind, delta)

	var p := to_local(player.global_position)
	var floor_now = camp_floor
	if player.is_on_floor():
		for i in player.get_slide_collision_count():
			var c = player.get_slide_collision(i)
			if c.get_normal().y < -0.5:
				floor_now = c.get_collider()
	if player.is_hiding or floor_now != camp_floor or p.distance_to(camp_anchor) > CAMP_RADIUS:
		camp_floor = floor_now
		camp_anchor = p
		camp_seconds = 0.0
	else:
		camp_seconds += delta

func _exit_tree():
	if is_instance_valid(player):
		player.sprite.self_modulate = Color.WHITE

# ---------- THE END ----------

func _win():
	beaten = true
	gameManager.lamp_beaten[room_index] = true
	player.sprite.self_modulate = Color.WHITE
	for modifier in active_modifiers:
		modifier.stop()
	lamp.set_state(lamp.State.DEAD)
	# everything goes dark, then the next room shows the way
	set_darkness(Color(0.03, 0.03, 0.045))
	await get_tree().create_timer(1.8, false).timeout
	if not is_inside_tree():
		return
	_unlock(next_door)
	_unlock(prev_door)
	$DoorSound.play()
	create_tween().tween_property($ExitLight, "energy", EXIT_LIGHT, 1.6).set_trans(Tween.TRANS_SINE)

func _unlock(door):
	door.is_locked = false
	door.get_node("Label").visible = true
	# already standing at the door?
	for body in door.get_node("InteractZone").get_overlapping_bodies():
		door._on_interact_zone_body_entered(body)

# you came back after winning
func _restore_beaten():
	beaten = true
	room_darkness = Color(0.03, 0.03, 0.045)
	$ExitLight.energy = EXIT_LIGHT
	lamp.set_state(lamp.State.DEAD)
	lamp.get_node("PowerDown").stop()
