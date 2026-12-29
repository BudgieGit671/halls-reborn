extends Node
class_name ButtonEffectsModule

@export var ease_type: Tween.EaseType
@export var trans_type: Tween.TransitionType
@export var tween_type: String
@export var anim_duration: float = 0.2
@export var scale_multiplier: float
@export var brightness_amount: float = 0.0
@export var move_x_amount: float = 0.0
@export var move_y_amount: float = 0.0
@onready var button: TextureButton = get_parent()

var tween: Tween
var original_position: Vector2
var original_scale: Vector2

func _ready() -> void:
	original_position = button.position
	original_scale = button.scale
	button.mouse_entered.connect(_on_mouse_hovered.bind(true))
	button.mouse_exited.connect(_on_mouse_hovered.bind(false))
	button.pressed.connect(_on_button_pressed)
	#button.pivot_offset_ratio = Vector2(0.5,0.5)

func _on_button_pressed() -> void:
	reset_tween()
	#if move_x_amount:
		#var target_position = original_position + Vector2(move_x_amount, 0.0)
		#tween.tween_property(button,"position", target_position, anim_duration)
	#if move_y_amount:
		#var target_position = original_position + Vector2(move_y_amount, 0.0)
		#tween.tween_property(button,"position", target_position, anim_duration)
	#if brightness_amount:
		#var target_color = Color(brightness_amount,brightness_amount,brightness_amount,1.0)
		#tween.tween_property(button,"modulate", target_color, anim_duration)
	if scale_multiplier:
		var target_scale = original_scale * scale_multiplier
		tween.tween_property(button,"scale", original_scale, anim_duration / 2).from(target_scale)
func _on_mouse_hovered(hovered: bool) -> void:
	reset_tween()
	if move_x_amount:
		var target_position = original_position + Vector2(move_x_amount if hovered else 0.0, 0.0)
		tween.tween_property(button,"position", target_position, anim_duration)
	if move_y_amount:
		var target_position = original_position + Vector2(move_y_amount if hovered else 0.0, 0.0)
		tween.tween_property(button,"position", target_position, anim_duration)
	if brightness_amount:
		var target_color = Color(brightness_amount,brightness_amount,brightness_amount,1.0) if hovered else Color.WHITE
		tween.tween_property(button,"modulate", target_color, anim_duration)
	if scale_multiplier:
		var target_scale = original_scale * scale_multiplier
		tween.tween_property(button,"scale", target_scale if hovered else original_scale, anim_duration)
func reset_tween() -> void:
	if tween:
		tween.kill()
	tween = create_tween().set_ease(ease_type).set_trans(trans_type).set_parallel(true)
