extends Node2D
@export var manual_item: String = ""
@export var closed_texture: Texture2D
@export var open_texture: Texture2D
@export var glass_closed_texture: Texture2D
@export var glass_open_texture: Texture2D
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
	item_sprite.offset = Vector2(0, -item_sprite.texture.get_height() / 2.0)
	if item_sprite.visible:
		item_sprite.texture = gameManager.get_item_world_texture(item)
		var spots = $ItemSpots.get_children()
		if not spots.is_empty():
			# same saved number + same spot count = same spot every visit
			var spot = spots[data["spot"] % spots.size()]
			item_sprite.position = spot.position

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
		prompt.visible = true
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
	if tween:
		tween.kill()
	tween = create_tween()
	tween.set_loops()
	tween.tween_property(prompt, "modulate:a", 0.0, 0.6)
	tween.tween_property(prompt, "modulate:a", 1.0, 0.6)

func stop_pulse():
	if tween:
		tween.kill()
	prompt.modulate.a = 1.0
