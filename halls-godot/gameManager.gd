extends Node

signal crouch_changed(is_crouching: bool)
signal fake_door_opened
signal door_opened(direction)   # a door was used (door.gd emits, main.gd listens)
signal entity_started           # Whisk's event begins (gameManager emits, main.gd listens)
signal light_broken(room_index, lamp_id)
signal flashlight_pressed                # hotbar -> flashlight
signal flashlight_toggled(is_on: bool)   # flashlight -> everyone else
signal item_collected(item_id: String)   # NEW: a container gave the player an item
signal hp_changed(new_hp: int, old_hp: int)
signal jumpscare_requested(source: String)

var player_crouching: bool = false
var current_room_index: int = 0
var max_room_reached: int = 0
var invincible: bool = false
var jumpscares_disabled: bool = false
var indicators_disabled: bool = false
var reduce_flashing: bool = false
var toggle_crouch: bool = false   # false = hold to crouch, true = press to toggle
var is_dying = false
var FAKE_DOOR_CHANCE := 0.5
var fork_choice := {} 

const SETTINGS_PATH = "user://settings.cfg"
const WorldScript = "res://world.gd"
# --- Player ---
const MAX_HP: int = 100
var hp: int = MAX_HP

# --- items ---
const FLASHLIGHT_MAX: float = 100.0
var has_flashlight: bool = false
var battery_count: int = 0
var flashlight_charge: float = FLASHLIGHT_MAX
# example key: "4_1" means room 4, slot 1
var collected_pickups: Dictionary = {}

# ---------- ROOM STATE REGISTRY (NEW) ----------
# Everything generated for a room is stored here the FIRST time it is visited.
# Later visits read it back instead of rolling again.
# Shape: { room_index: { "containers": { "SlotName": {"item": "", "opened": false, "variant": 0} } } }
var room_states := {}
var flashlight_spawned: bool = false   # true once a container was rolled to hold the flashlight

# --- container tuning ---
const CONTAINER_MIN_ROOM: int = 1            # rooms 0 and 1 are fixed, no containers there
const CONTAINER_ROOM_CHANCE: float = 0.6     # chance a room has any containers at all
const CONTAINER_FULL_CHANCE: float = 0.25    # chance a container holds an item (else empty)
const BATTERY_START_ROOM: int = 3            # batteries can't appear before this room
const BATTERY_WEIGHT: float = 3.0            # how common batteries are among item rolls
# --- closet + layout tuning ---
const CLOSET_MIN_ROOM: int = 1
const CLOSET_ROOM_CHANCE: float = 1.0
const LAYOUT_FALLOFF: float = 0.5   # each extra "1" in a layout multiplies its weight by this

# icons used by the hotbar. Change the paths to your own images.
const ITEM_ICONS := {
	"flashlight": "res://raw_assets/textures/gui/slots/Flashlight.png",
	#"battery": "res://raw_assets/textures/gui/slots/Battery.png",
}

const ITEM_WORLD_TEXTURES := {
	"flashlight": "res://raw_assets/textures/gui/items/Flashlight_item.png",
	#"battery": "res://path/to/battery_world.png",
}

# --- Stash (every closet has one) ---

const STASH_MIN_TIME: float = 8.0       # shortest time you can hide before eviction
const STASH_MAX_TIME: float = 10.0     # longest (re-rolled every time you hide)
const STASH_WARN_DURATION: float = 4.0  # seconds of warning flashes before eviction
const STASH_FLASH_START: float = 1.2    # average seconds between flashes when the warning begins
const STASH_FLASH_END: float = 0.1      # average seconds between flashes just before eviction
const STASH_STUN: float = 3.0           # seconds frozen after being thrown out
const STASH_LOCKOUT: float = 4.0        # seconds before that closet can be used again
const STASH_KILLS: bool = false         # true = jumpscare instead of eviction
const STASH_MAX_DIM: float = 0.85    # how dark it gets at eviction (1.0 = pitch black)
const STASH_DIM_START: float = 0.3   # dimming begins after this fraction of the hiding time (0.0 = from the start)
const STASH_REDUCED_MIN_GAP: float = 0.4   # minimum seconds between flashes in reduced mode
const STASH_BURST_START: float = 0.5       # warning progress at which bursts can begin
const STASH_LATE_EXIT_WINDOW: float = 2.0   # seconds before eviction that counts as "late"
const STASH_LATE_EXIT_STUN: float = 1.2     # stun length for a late exit (full eviction uses STASH_STUN)
const STASH_RING_MIN_DB: float = -75.0      # volume when the warning starts
const STASH_RING_MAX_DB: float = -2.0       # volume at the moment of eviction
const STASH_RING_FADE: float = 4.0          # seconds the ringing takes to fade after you leave
const STASH_DAMAGE: int = 50
const LETHAL_DAMAGE: int = 99999   # Whisk and Dupe: always kill, whatever MAX_HP is
const MURK_DAMAGE: int = 40

# ---------- STILL ----------

const STILL_FIRST_ROOM: int = 3
const STILL_CHANCE: float = 0.06            # chance per room (rolled once per room per run)
const STILL_MIN_GAP: int = 6                # rooms between two Stills
const STILL_DURING_WHISK: bool = false
const STILL_SPAWN_DELAY := Vector2(1.0, 3.0)   # seconds after you get control of the room
const STILL_IDLE_TIME := Vector2(0.5, 0.7)     # pupil rests in the center before scanning
const STILL_LIFETIME := Vector2(8.0, 12.0)
const STILL_MOVE_TIME_BONUS: float = 3.0       # movement adds this, capped at the rolled lifetime
const STILL_RANGE: float = 650.0
const STILL_WALL_MASK: int = 1                 # physics layer(s) that block its sight
const STILL_MOVE_SPEED: float = 20.0           # px/s that counts as "moving"
const STILL_HIT_DAMAGE: int = 20
const STILL_HIT_COOLDOWN: float = 0.2
const STILL_EXIT_DAMAGE: int = 40              # leaving a closet it appeared during
const STILL_EVICT_DAMAGE: int = 75             # stash throws you out while it's there
const STILL_FORCE_ROOMS := []                  # testing: [3] forces Still in room 3

var still_active: bool = false
var still_trap_closet = null     # the closet you were standing in front of when it appeared
var still_exit_punish: bool = false
var still_rooms_done := {}
var last_still_room: int = -100

# ---------- LAMP (boss) ----------
var lamp_beaten := {}   # { room_index: true } once the Lamp was shut down in that room

# ---------- EVENT GENERATION ----------
const EVENT_ROOMS: int = 100

# One entry per entity. Add another entry here when you add a new entity.
const ENTITY_RULES := {
	"Whisk": {
		"first_room": 3,        # never appears before this room
		"min_gap": 4,           # rooms of silence after one appears
		"max_gap": 14,          # forced by now (set very high to disable)
		"base_chance": 0.12,    # chance per room once min_gap has passed
		"ramp": 0.06,           # extra chance for each further room without one
		"max_chance": 0.6,
	},
	"Still": {
		"first_room": 3,
		"min_gap": 6,
		"max_gap": 9999,        # never forced
		"base_chance": 0.06,
		"ramp": 0.0,            # stays rare no matter how long it's been
		"max_chance": 0.06,
	},
}

const DARK_FIRST_ROOM: int = 3
const DARK_CHANCE: float = 0.25    # your old code actually used 1 in 3

# Leave empty for normal play. While testing, force events: {3: "Whisk", 2: "Dark"}
const TEST_EVENTS := {3: "Still"}
const DEBUG_EVENTS: bool = true   # prints the generated events at the start of each run

func generate_events():
	events.clear()
	events.resize(EVENT_ROOMS)

	# 1) entities, rolled room by room
	for entity in ENTITY_RULES:
		var rule = ENTITY_RULES[entity]
		var last_room: int = rule["first_room"] - rule["min_gap"]
		for room in range(rule["first_room"], EVENT_ROOMS):
			if events[room] != "":
				continue                         # another entity already took this room
			var gap = room - last_room
			if gap < rule["min_gap"]:
				continue
			var chance = minf(rule["base_chance"] + (gap - rule["min_gap"]) * rule["ramp"], rule["max_chance"])
			if gap >= rule["max_gap"] or randf() < chance:
				events[room] = entity
				last_room = room

	# 2) dark rooms, only on empty rooms whose neighbours are also empty
	for room in range(DARK_FIRST_ROOM, EVENT_ROOMS - 1):
		if events[room] == "" and events[room - 1] == "" and events[room + 1] == "" \
				and randf() < DARK_CHANCE:
			events[room] = "Dark"

	# 3) forced test events
	for room in TEST_EVENTS:
		events[room] = TEST_EVENTS[room]

	if DEBUG_EVENTS:
		var found := []
		for i in events.size():
			if events[i] != "":
				found.append("%d:%s" % [i, events[i]])
		print("Events this run: ", ", ".join(found))

func roll_still(room: int) -> bool:
	print("roll_still room=", room, " event=", get_event(room), " active=", still_active, " entity_active=", entity_active)
	if still_active or still_rooms_done.has(room):
		return false
	if get_event(room) != "Still":
		return false
	if entity_active and not STILL_DURING_WHISK:
		return false   # Whisk is mid-rush
	still_rooms_done[room] = true   # once per room per run
	return true

func _ready():
	add_child(music_player)
	load_settings()
	generate_events()
	load_paintings()
	run_seed = randi()

func save_settings() -> void:
	var config = ConfigFile.new()
	config.set_value("Gameplay","invincible",invincible)
	config.set_value("Gameplay","jumpscares_disabled",jumpscares_disabled)
	config.set_value("Gameplay","indicators_disabled",indicators_disabled)
	config.set_value("Gameplay","reduce_flashing",reduce_flashing)
	config.set_value("Gameplay","toggle_crouch",toggle_crouch)
	var error = config.save(SETTINGS_PATH)
	if error != OK:
		print("Failed to save settings: ", error)

func load_settings() -> void:
	var config = ConfigFile.new()
	var error = config.load(SETTINGS_PATH)
	if error != OK:
		print ("No saved settings found. Using default values.")
		return
	invincible = config.get_value("Gameplay", "invincible", false)
	jumpscares_disabled = config.get_value("Gameplay", "jumpscares_disabled", false)
	indicators_disabled = config.get_value("Gameplay", "indicators_disabled", false)
	reduce_flashing = config.get_value("Gameplay", "reduce_flashing", false)
	toggle_crouch = config.get_value("Gameplay", "toggle_crouch", false)

func get_item_world_texture(item_id: String) -> Texture2D:
	var path: String = ITEM_WORLD_TEXTURES.get(item_id, "")
	if path != "" and ResourceLoader.exists(path):
		return load(path)
	return get_item_icon(item_id)

func get_item_icon(item_id: String) -> Texture2D:
	var path: String = ITEM_ICONS.get(item_id, "")
	if path != "" and ResourceLoader.exists(path):
		return load(path)
	return null

# 0.0 - 1.0 for items that drain, -1.0 for items that don't
func get_item_charge(item_id: String) -> float:
	match item_id:
		"flashlight":
			return flashlight_charge / FLASHLIGHT_MAX
	return -1.0

func _parse_layout(text: String) -> Dictionary:
	var parts = text.strip_edges().split(":")
	var bits: String = parts[0]
	var ones = bits.count("1")
	var weight = float(parts[1]) if parts.size() > 1 else pow(LAYOUT_FALLOFF, maxi(ones - 1, 0))
	return {"bits": bits, "weight": weight, "ones": ones}

# Picks one valid layout (weighted). kind is "closet" or "container".
# taken = slot names already used by something with priority.
func _pick_layout(rng: RandomNumberGenerator, layouts: Array, slots: Array, kind: String, taken: Dictionary) -> String:
	var options := []
	var total := 0.0
	for text in layouts:
		var l = _parse_layout(text)
		if l["ones"] == 0 or l["bits"].length() != slots.size():
			continue
		var ok = true
		for i in l["bits"].length():
			if l["bits"][i] != "1":
				continue
			var s = slots[i]
			if not s["available"] or not s["allows_" + kind] or taken.has(s["name"]):
				ok = false
				break
		if ok:
			options.append(l)
			total += l["weight"]
	if options.is_empty():
		return ""
	var roll = rng.randf() * total
	for l in options:
		roll -= l["weight"]
		if roll <= 0.0:
			return l["bits"]
	return options[-1]["bits"]

# Generates (once) and returns this room's closets and containers.
func get_room_furniture(room: int, slots: Array, closet_layouts: Array, container_layouts: Array,
		closet_variants: int, container_variants: int) -> Dictionary:
	if room_states.has(room):
		return room_states[room]

	var rng = RandomNumberGenerator.new()
	rng.seed = hash([run_seed, room, "furniture"])
	var closets := {}
	var containers := {}

	# closets first: they have priority
	if room >= CLOSET_MIN_ROOM and rng.randf() < CLOSET_ROOM_CHANCE:
		var bits = _pick_layout(rng, closet_layouts, slots, "closet", {})
		for i in bits.length():
			if bits[i] == "1":
				closets[slots[i]["name"]] = {"variant": rng.randi() % maxi(closet_variants, 1)}

	# containers only get the slots the closets left free
	if room >= CONTAINER_MIN_ROOM and rng.randf() < CONTAINER_ROOM_CHANCE:
		var bits = _pick_layout(rng, container_layouts, slots, "container", closets)
		for i in bits.length():
			if bits[i] != "1":
				continue
			var item := ""
			if rng.randf() < CONTAINER_FULL_CHANCE:
				item = _roll_container_item(rng, room)
			containers[slots[i]["name"]] = {
				"item": item,
				"opened": false,
				"variant": rng.randi() % maxi(container_variants, 1),
				"spot": rng.randi(),
			}

	room_states[room] = {"closets": closets, "containers": containers}
	return room_states[room]

# Decides WHAT a full container holds
func _roll_container_item(rng: RandomNumberGenerator, room: int) -> String:
	# the flashlight comes first, and only one is ever generated per run
	if not has_flashlight and not flashlight_spawned:
		flashlight_spawned = true
		return "flashlight"
	# batteries only make sense once the flashlight exists, and not too early
	#if (has_flashlight or flashlight_spawned) and room >= BATTERY_START_ROOM:
		#return "battery"
	return ""

func is_container_opened(room: int, slot_name: String) -> bool:
	if not room_states.has(room):
		return false
	return room_states[room]["containers"].get(slot_name, {}).get("opened", false)

func get_container_data(room: int, slot_name: String) -> Dictionary:
	return room_states[room]["containers"][slot_name]

# For containers placed by hand in a room scene (not spawned from ContainerSlots)
func register_manual_container(room: int, slot_name: String, item: String):
	if not room_states.has(room):
		room_states[room] = {"containers": {}}
	var saved = room_states[room]["containers"]
	if not saved.has(slot_name):
		saved[slot_name] = {"item": item, "opened": false, "variant": 0, "spot": randi()}

# Returns true if this hit started a jumpscare / death
func damage_player(amount: int, source: String = "", jumpscare: bool = false) -> bool:
	if is_dying or invincible:
		return false

	var old = hp
	hp = maxi(hp - amount, 0)
	hp_changed.emit(hp, old)

	if jumpscare or hp <= 0:
		jumpscare_requested.emit(source)
		return true
	return false

func heal_player(amount: int):
	var old = hp
	hp = mini(hp + amount, MAX_HP)
	hp_changed.emit(hp, old)

# Marks a container opened and returns the item inside ("" if empty)
func open_container(room: int, slot_name: String) -> String:
	if not room_states.has(room) or not room_states[room]["containers"].has(slot_name):
		return ""
	var data = room_states[room]["containers"][slot_name]
	data["opened"] = true
	return data["item"]

# Applies an item's effect. Called when the player takes it out of a container.
func collect_item(item_id: String):
	match item_id:
		"flashlight":
			has_flashlight = true
			flashlight_charge = FLASHLIGHT_MAX
		"battery":
			battery_count += 1
	item_collected.emit(item_id)

# ---------- ENTITY STATE ----------
var entity_active: bool = false
var entity_room_index: int = -3   # Whisk updates this itself as it travels

const ENTITY_SPAWN_DELAY: int = 3   # Whisk starts this many rooms behind the player

# ---------- EVENTS ----------
# events[5] == "Whisk" means "Whisk starts when you first reach room 5"
var events: Array[String] = []
var lights_flickering: bool = false
var lights_off: bool = false
var broken_lights := {}
var flicker_time_left: float = 0.0
const FLICKER_TIME := Vector2(2.0, 3.0)
const PAINTING_FOLDER := "res://raw_assets/textures/paintings/"   # change to wherever your 61 images are
var paintings: Array[Texture2D] = []
var run_seed: int = 0    # changes every run, so paintings differ between runs

# --------- MUSIC -------------
var music_player := AudioStreamPlayer.new()
var _music_tween: Tween


func _process(delta):
	if flicker_time_left > 0.0:
		flicker_time_left -= delta
		if flicker_time_left <= 0.0:
			lights_flickering = false   # the lights controllers notice this and restore the power

func start_flicker():
	lights_flickering = true
	flicker_time_left = randf_range(FLICKER_TIME.x, FLICKER_TIME.y)

func is_light_broken(room: int, lamp_id: int) -> bool:
	return broken_lights.has(room) and broken_lights[room].has(lamp_id)

func break_light(room: int, lamp_id: int):
	if not broken_lights.has(room):
		broken_lights[room] = {}
	broken_lights[room][lamp_id] = true
	light_broken.emit(room, lamp_id)


# Safe lookup: returns "" outside the list instead of crashing
func get_event(index: int) -> String:
	if index < 0 or index >= events.size():
		return ""
	return events[index]

# Called by the main scene every time a room finishes loading
func on_room_changed(new_index: int):
	current_room_index = new_index
	var new_record = current_room_index > max_room_reached
	if new_record:
		max_room_reached = current_room_index
	
	# start a Whisk event only the FIRST time you reach its room
	if new_record and not entity_active \
			and current_room_index >= ENTITY_SPAWN_DELAY \
			and get_event(current_room_index) == "Whisk":
		entity_active = true
		start_flicker()
		entity_room_index = current_room_index - ENTITY_SPAWN_DELAY
		entity_started.emit()

# Whisk calls this when its rush is over
func end_entity_event():
	entity_active = false
	lights_flickering = false

# Brings everything back to the start after dying
func reset_run():
	hp = MAX_HP
	hp_changed.emit(hp, hp)
	current_room_index = 0
	max_room_reached = 0
	entity_active = false
	lights_flickering = false
	flicker_time_left = 0.0
	entity_room_index = -ENTITY_SPAWN_DELAY
	still_active = false
	still_trap_closet = null
	still_exit_punish = false
	still_rooms_done.clear()
	lamp_beaten.clear()
	broken_lights.clear()
	fork_choice.clear()
	room_states.clear()
	flashlight_spawned = false
	is_dying = false
	run_seed = randi()
	generate_events()

func reset_items():
	has_flashlight = false
	battery_count = 0
	flashlight_charge = FLASHLIGHT_MAX
	collected_pickups.clear()

func is_entity_in_player_room() -> bool:
	return entity_active and entity_room_index == current_room_index

func get_entity_distance() -> int:
	return abs(current_room_index - entity_room_index)

func load_paintings():
	var names: Array[String] = []
	for file in DirAccess.get_files_at(PAINTING_FOLDER):
		# exported games list files as "x.png.import", so strip that suffix
		var clean = file.trim_suffix(".import").trim_suffix(".remap")
		if clean.get_extension() in ["png", "jpg", "jpeg", "webp"] and not names.has(clean):
			names.append(clean)
	names.sort()   # folder order isn't guaranteed; sorting keeps results consistent
	for n in names:
		paintings.append(load(PAINTING_FOLDER + n))
	print("Loaded ", paintings.size(), " paintings")

func fork_rng(room: int) -> RandomNumberGenerator:
	var rng = RandomNumberGenerator.new()
	rng.seed = hash([run_seed, room, "fork"])
	return rng

func room_has_fake_door(room: int) -> bool:
	return fork_rng(room).randf() < FAKE_DOOR_CHANCE

# Which path leads to the REAL door
func get_real_path(room: int) -> String:
	var rng = RandomNumberGenerator.new()
	rng.seed = hash([run_seed, room, "real_path"])
	return "up" if rng.randf() < 0.5 else "down"

func get_whisk_branch(room: int) -> String:
	return get_real_path(room)

func play_music(stream: AudioStream, volume_db: float = 0.0) -> void:
	if music_player.playing and music_player.stream == stream:
		return
	if _music_tween:
		_music_tween.kill()
	music_player.stream = stream
	music_player.volume_db = volume_db
	music_player.play()

func fade_out_music(duration: float = 3.0) -> void:
	if not music_player.playing:
		return
	if _music_tween:
		_music_tween.kill()
	_music_tween = create_tween()
	_music_tween.tween_property(music_player, "volume_db", -80.0, duration)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await _music_tween.finished
	music_player.stop()
	music_player.volume_db = 0.0
