extends Node2D
@export var manual_item: String = ""
@export var closed_texture: Texture2D
@export var open_texture: Texture2D
@export var glass_closed_texture: Texture2D
@export var glass_open_texture: Texture2D
@export var prop_textures: Array[Texture2D] = []   # decorative props for this container type
@export_range(0.0, 1.0) var prop_chance := 0.6     # chance each free spot gets a prop
@export var prop_max_size := Vector2(32, 32)        # props are shrunk to fit this box
@onready var item_sprite = $ItemDisplay
@onready var prompt = $Prompt
var room_index := -1
var slot_id := ""
var is_open := false
var player_nearby := false
var tween: Tween

func _ready():
	prompt.visible = false
	$Back.texture = closed_texture
	$Glass.texture = glass_closed_texture
	$InteractZone.body_entered.connect(_on_body_entered)
	$InteractZone.body_exited.connect(_on_body_exited)
	call_deferred("_check_manual")

# World calls this right after creating the container
func setup(room: int, slot: String):
	PromptUtil.lift(prompt, self)
	room_index = room
	slot_id = slot
	var data = gameManager.get_container_data(room, slot)
	var opened = data["opened"]
	if opened:
		is_open = true
		$Back.texture = open_texture
		$Glass.texture = glass_open_texture

	# show the item only if the container holds one and it hasn't been taken
	var item = data["item"]
	item_sprite.visible = item != "" and not opened
	item_sprite.texture = gameManager.get_item_world_texture(item)
	item_sprite.centered = true
	# shift the texture up by half its height, so its BOTTOM edge sits on the node's origin
	
	if item_sprite.visible:
		item_sprite.texture = gameManager.get_item_world_texture(item)
		item_sprite.offset = Vector2(0, -item_sprite.texture.get_height() / 2.0)
		var spots = $ItemSpots.get_children()
		if not spots.is_empty():
			# same saved number + same spot count = same spot every visit
			var spot = spots[data["spot"] % spots.size()]
			item_sprite.global_position = spot.global_position
	spawn_props(data)

# Which spot the item uses. Must match the formula used in setup().
func get_item_spot_index(data: Dictionary, spot_count: int) -> int:
	if data["item"] == "" or spot_count == 0:
		return -1   # empty container: no spot is reserved
	return data["spot"] % spot_count

func spawn_props(data: Dictionary) -> void:
	for old in $Props.get_children():
		old.queue_free()
	if prop_textures.is_empty():
		return

	var spots = $ItemSpots.get_children()
	var item_spot = get_item_spot_index(data, spots.size())

	# seeded from the saved number, so the same props show on every visit
	var rng = RandomNumberGenerator.new()
	rng.seed = hash([data["spot"], "props"])

	for i in spots.size():
		var roll = rng.randf()   # always roll, so one spot doesn't shift the others
		var tex = prop_textures[rng.randi() % prop_textures.size()]
		if i == item_spot or roll > prop_chance:
			continue   # the item's spot stays clear, other spots may stay empty

		var prop = Sprite2D.new()
		prop.texture = tex
		var fit = min(prop_max_size.x / tex.get_width(), prop_max_size.y / tex.get_height())
		prop.scale = Vector2(fit, fit)
		prop.offset = Vector2(0, -tex.get_height() / 2.0)   # bottom edge on the marker
		$Props.add_child(prop)
		prop.global_position = spots[i].global_position

# If World never called setup(), this container was placed by hand in the room
func _check_manual():
	if room_index != -1:
		return
	var room = gameManager.current_room_index
	var slot = str(name)
	gameManager.register_manual_container(room, slot, manual_item)
	setup(room, slot)

func _on_body_entered(body):
	if is_open:
		return
	if body.is_in_group("player"):
		player_nearby = true
		prompt.visible = true if gameManager.indicators_disabled == false else false
		start_pulse()

func _on_body_exited(body):
	if body.is_in_group("player"):
		player_nearby = false
		prompt.visible = false
		stop_pulse()

func _input(event):
	if is_open or not player_nearby or not event.is_action_pressed("interact"):
		return
	var player = get_tree().get_first_node_in_group("player")
	if player == null or player.is_hiding or gameManager.is_dying:
		return
	get_viewport().set_input_as_handled()   # so a door next to it doesn't also react to this E press
	open(player)

func open(player):
	is_open = true
	player_nearby = false
	prompt.visible = false
	stop_pulse()
	$Back.texture = open_texture
	$Glass.texture = glass_open_texture
	item_sprite.visible = false
	$Open.play()

	# saves "opened" in the registry and returns what was inside
	var item = gameManager.open_container(room_index, slot_id)
	if item != "":
		gameManager.collect_item(item)
		# the flashlight lives in the hotbar; batteries are just a counter for now
		if item == "flashlight":
			player.add_item({"id": item, "icon": gameManager.get_item_icon(item)})

func start_pulse():
	if gameManager.indicators_disabled:
		return
	if tween:
		tween.kill()
	tween = create_tween()
	tween.set_loops()
	tween.tween_property(prompt, "modulate:a", 0.0, 0.6)
	tween.tween_property(prompt, "modulate:a", 1.0, 0.6)

func stop_pulse():
	if gameManager.indicators_disabled:
		return
	if tween:
		tween.kill()
	prompt.modulate.a = 1.0
