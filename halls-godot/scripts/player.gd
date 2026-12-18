extends CharacterBody2D
@onready var sprite = $AnimatedSprite2D
const SPEED = 250
const JUMP_VELOCITY = -500.0
const CROUCH_SPEED = 120
var is_crouching := false
var crouch_toggled := false   # the remembered state in toggle mode
@export var sfx_door_open: AudioStreamPlayer

var inventory: Array = [
	# {"id": "flashlight", "icon": preload("res://raw_assets/textures/gui/slots/Flashlight.png")}
]
@onready var hotbar = $"../HUD/Hotbar"
# Hiding
	
var is_hiding = false
var is_stunned := false
var stun_gen := 0   # lets a new stun (or a restart) cancel an old one

func _ready() -> void:
	hotbar.refresh(inventory)

func add_item(item: Dictionary) -> void:
	inventory.append(item)
	hotbar.refresh(inventory)

func remove_item(item: Dictionary) -> void:
	inventory.erase(item)
	hotbar.refresh(inventory)

func set_hidden(value: bool):
	if !velocity.y:
		is_hiding = value
		$Flashlight.visible = !value
		$AnimatedSprite2D.visible = !value
		apply_collision()
		set_physics_process(!value)

func stun(duration: float) -> void:
	stun_gen += 1
	var my_gen = stun_gen
	is_stunned = true
	velocity = Vector2.ZERO
	set_physics_process(false)          # no movement, no idle/walk overwriting the animation
	if sprite.sprite_frames.has_animation("tired"):
		sprite.play("tired")

	await get_tree().create_timer(duration).timeout
	if my_gen != stun_gen or gameManager.is_dying:
		return                          # cancelled, or the player died meanwhile
	is_stunned = false
	set_physics_process(true)           # idle / walk takes over again by itself

func cancel_stun() -> void:
	stun_gen += 1
	is_stunned = false

# Movement

func _physics_process(delta: float) -> void:
	update_crouch()
	if not is_on_floor():
		velocity += get_gravity() * delta
	if Input.is_action_pressed("jump") and is_on_floor() and not is_crouching:
		velocity.y = JUMP_VELOCITY
	var current_speed = CROUCH_SPEED if is_crouching else SPEED
	var direction := Input.get_axis("left", "right")
	if direction:
		play_anim("walk")
		sprite.flip_h = direction < 0
		velocity.x = direction * current_speed
	else:
		play_anim("idle")
		velocity.x = move_toward(velocity.x, 0, SPEED)
	move_and_slide()

# ---------- CROUCHING ----------

func update_crouch() -> void:
	var wants_crouch: bool
	if gameManager.toggle_crouch:
		# press once to crouch, press again to stand
		if Input.is_action_just_pressed("crouch") and (is_on_floor() or is_crouching):
			crouch_toggled = not crouch_toggled
		wants_crouch = crouch_toggled
	else:
		crouch_toggled = false              # switching back to hold mode clears the toggle
		wants_crouch = Input.is_action_pressed("crouch")

	if wants_crouch and not is_crouching and is_on_floor():
		set_crouching(true)
	elif not wants_crouch and is_crouching and can_stand():
		set_crouching(false)                # still only stands if there's room

func set_crouching(value: bool) -> void:
	is_crouching = value
	gameManager.player_crouching = value
	gameManager.crouch_changed.emit(value)
	apply_collision()

# Exactly one shape is active, and neither is while hiding in a closet
func apply_collision() -> void:
	$StandingShape.disabled = is_hiding or is_crouching
	$CrouchShape.disabled = is_hiding or not is_crouching

# Asks the physics world: would the standing shape overlap anything right now?
func can_stand() -> bool:
	var stand = $StandingShape
	var query = PhysicsShapeQueryParameters2D.new()
	query.shape = stand.shape
	# raised 2 px so the floor under the feet doesn't count as an obstacle
	query.transform = global_transform * Transform2D(0.0, stand.position + Vector2(0, -2))
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()

# Forces standing with no check (used on restart)
func reset_crouch() -> void:
	is_crouching = false
	crouch_toggled = false
	gameManager.player_crouching = false
	apply_collision()

# plays "walk_crouch" instead of "walk" when crouching, if that animation exists
func play_anim(anim: String) -> void:
	var name = anim + "_crouch" if is_crouching else anim
	if sprite.sprite_frames.has_animation(name):
		sprite.play(name)
	else:
		sprite.play(anim)

# Inventory

# Empties the inventory and the hotbar (called when a new run starts)
func reset_inventory() -> void:
	inventory.clear()
	hotbar.refresh(inventory)
