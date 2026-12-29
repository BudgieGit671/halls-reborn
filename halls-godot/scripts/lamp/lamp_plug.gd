extends Node2D
# One of the Lamp's plugs. Hold "interact" next to it to pull it out.
# Letting go or walking away loses the progress, and the noise attracts the Lamp.

signal pulled(plug)
signal noise(pos: Vector2)

@export var hold_time := 2.0
@export var noise_every := 0.7
@export var reach := 75.0                   # how close you must be (room units)

const PROMPT_BASE := 0.22
var room = null
var player = null
var cable_color := Color.WHITE
var box_position := Vector2.ZERO            # where the cable comes from (room coordinates)
var progress := 0.0
var noise_left := 0.0
var done := false
var holding := false
var sag := 0.0                              # 0 = plugged in, 1 = fallen

@onready var plug: Sprite2D = $Plug
@onready var prompt: Sprite2D = $Prompt
@onready var cable: Line2D = $Cable
@onready var ring = $Ring

func setup(p_room, color: Color, from: Vector2):
	room = p_room
	cable_color = color
	box_position = from
	plug.modulate = color
	$Led.color = color
	cable.default_color = color.darkened(0.25)
	ring.draw.connect(_draw_ring)
	prompt.visible = false
	PromptUtil.lift(prompt, self)
	PromptUtil.lift(ring, self)
	_update_cable()

func in_reach() -> bool:
	if done or player == null or player.is_hiding or player.is_stunned:
		return false
	var d: Vector2 = room.to_local(player.global_position) - position
	return absf(d.x) < reach and absf(d.y) < 80.0

func _process(delta):
	if room == null or done:
		return
	var near := in_reach() and not gameManager.is_dying
	prompt.visible = near and not gameManager.indicators_disabled
	prompt.modulate.a = 1.0 if holding else 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.005)
	# has to start next to the plug: holding the key while walking in doesn't count
	if near and Input.is_action_just_pressed("interact"):
		holding = true
		noise_left = 0.0
		$PullSound.play()
	if holding and (not near or not Input.is_action_pressed("interact")):
		holding = false
		progress = 0.0
		plug.position = Vector2(0, 4)
		$PullSound.stop()
		ring.queue_redraw()
	if not holding:
		return
	progress += delta / hold_time
	noise_left -= delta
	if noise_left <= 0.0:
		noise_left = noise_every
		noise.emit(position)
	plug.position = Vector2(randf_range(-2.0, 2.0), 4 - progress * 9.0)
	ring.queue_redraw()
	if progress >= 1.0:
		_finish()

func _finish():
	done = true
	holding = false
	prompt.visible = false
	ring.visible = false
	$PullSound.stop()
	$PopSound.play()
	$Sparks.restart()
	$Led.enabled = false
	# the cable goes dead and falls
	var t := create_tween().set_parallel(true)
	t.tween_method(func(v): sag = v; _update_cable(), 0.0, 1.0, 0.7).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	t.tween_property(cable, "default_color", Color(0.12, 0.11, 0.1), 0.7)
	t.tween_property(plug, "modulate", cable_color.darkened(0.55), 0.7)
	pulled.emit(self)

# from the power box, along the wall, into the socket
func _update_cable():
	var from := box_position - position
	var to := Vector2(0, -24).lerp(Vector2(34, 62), sag)
	var points := PackedVector2Array()
	for i in 33:
		var t := i / 32.0
		var p := from.lerp(to, t)
		p.y += sin(t * PI) * (60.0 + from.length() * 0.10)
		p.x += sin(t * TAU * 2.0) * 14.0 * sin(t * PI)
		points.append(p)
	cable.points = points
	plug.position = Vector2(0, 4).lerp(Vector2(34, 60), sag)
	plug.rotation = sag * 1.9

func _draw_ring():
	if progress <= 0.0:
		return
	ring.draw_arc(Vector2.ZERO, 30.0, 0, TAU, 40, Color(0, 0, 0, 0.6), 9.0, true)
	ring.draw_arc(Vector2.ZERO, 30.0, -PI / 2, -PI / 2 + TAU * progress, 40, cable_color.lightened(0.35), 6.0, true)
