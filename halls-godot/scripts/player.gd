extends CharacterBody2D
@onready var sprite = $AnimatedSprite2D
const SPEED = 250
const JUMP_VELOCITY = -500.0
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
		$CollisionShape2D.disabled = value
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
	# Add the gravity.
	if not is_on_floor():
		velocity += get_gravity() * delta
	# Handle jump.
	if Input.is_action_pressed("jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY
	# Get the input direction and handle the movement/deceleration.
	# As good practice, you should replace UI actions with custom gameplay actions.
	var direction := Input.get_axis("left", "right")
	if direction:
		sprite.play("walk")
		sprite.flip_h = direction < 0
		velocity.x = direction * SPEED
	else:
		sprite.play("idle")
		velocity.x = move_toward(velocity.x, 0, SPEED)
	move_and_slide()

# Inventory

# Empties the inventory and the hotbar (called when a new run starts)
func reset_inventory() -> void:
	inventory.clear()
	hotbar.refresh(inventory)
