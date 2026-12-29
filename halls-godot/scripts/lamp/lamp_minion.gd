extends Node2D
# A ball that hops around the room. It never hurts you: if it sees you staying in the same
# place for longer than camp_time, it laughs: the Lamp comes to look, and covers stop
# hiding you for a few seconds (laugh_exposes in lamp_boss_room.gd).

signal laughed(pos: Vector2)      # where the PLAYER is

@export var camp_time := 5.0
@export var sight := 640.0
@export var hop_distance := 540.0
@export var laugh_cooldown := 6.0

var room = null
var player = null
var spots: Array = []             # places on the platforms it can land on
var from := Vector2.ZERO
var to := Vector2.ZERO
var hop := 1.0                    # 0 -> 1 along the jump
var hop_time := 1.0
var rest := 0.0
var cooldown := 0.0
var laughing := 0.0
var gone := false

@onready var sprite: Sprite2D = $Sprite

func _ready():
	from = position
	to = position
	rest = randf_range(0.2, 1.0)
	scale = Vector2.ZERO
	create_tween().tween_property(self, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _physics_process(delta):
	if gone or gameManager.is_dying:
		return
	cooldown -= delta
	if laughing > 0.0:
		laughing -= delta
		sprite.offset.y = -absf(sin(laughing * 18.0)) * 14.0
		sprite.rotation = sin(laughing * 18.0) * 0.2
		if laughing <= 0.0:
			$Sprite.texture = preload("res://raw_assets/textures/sprites/entities/lamp/minion_idle.png")
			sprite.offset.y = 0.0
			sprite.rotation = 0.0
		return
	if room.camp_seconds >= camp_time and cooldown <= 0.0 and _sees_player():
		_laugh()
		return
	if hop < 1.0:
		hop = minf(hop + delta / hop_time, 1.0)
		position = from.lerp(to, hop) + Vector2(0, -sin(hop * PI) * (60.0 + maxf(from.y - to.y, 0.0) * 0.35))
		sprite.rotation += delta * signf(to.x - from.x) * 7.0
		if hop >= 1.0:
			rest = randf_range(0.15, 1.1)
			sprite.rotation = 0.0
	else:
		rest -= delta
		sprite.scale = Vector2.ONE * 0.25 * Vector2(1.0 + 0.06 * sin(rest * 9.0), 1.0 - 0.06 * sin(rest * 9.0))
		if rest <= 0.0:
			_next_hop()

func _next_hop():
	var options := []
	for s in spots:
		var d: float = s.distance_to(position)
		if d > 40.0 and d < hop_distance:
			options.append(s)
	from = position
	to = options.pick_random() if not options.is_empty() else spots.pick_random()
	hop = 0.0
	hop_time = clampf(from.distance_to(to) / 300.0, 0.45, 1.4)

func _sees_player() -> bool:
	if player.is_hiding:
		return false
	var p: Vector2 = room.to_local(player.global_position)
	if p.distance_to(position) > sight:
		return false
	var query := PhysicsRayQueryParameters2D.create(global_position + Vector2(0, -12), player.global_position, 1)
	query.exclude = [player.get_rid()]
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

func _laugh():
	laughing = 1.6
	cooldown = laugh_cooldown
	sprite.rotation = 0.0
	sprite.texture = preload("res://raw_assets/textures/sprites/entities/lamp/minion_laugh.png")
	var s: AudioStreamPlayer2D = [$Laugh1, $Laugh2].pick_random()
	s.pitch_scale = randf_range(0.9, 1.15)
	s.play()
	laughed.emit(room.to_local(player.global_position))

func vanish():
	gone = true
	var t := create_tween()
	t.tween_property(self, "scale", Vector2.ZERO, randf_range(0.2, 0.5)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	t.tween_callback(queue_free)
