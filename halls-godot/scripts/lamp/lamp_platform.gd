@tool
extends StaticBody2D
# A one-way platform for the Lamp room. Change `width` in the Inspector: texture, collision
# and the shadow it casts all follow. The origin is the CENTER of its top edge.

const FLOOR_TEX := preload("res://raw_assets/textures/environment/special rooms/Lamp/platform_floor.png")
const STEP_TEX := preload("res://raw_assets/textures/environment/special rooms/Lamp/platform_step.png")
const TEX_SCALE := 0.5      # the textures are drawn at 2x

@export var width := 200.0:
	set(value):
		width = maxf(value, 60.0)
		_rebuild()
@export var is_step := false:      # true = small metal step, false = big carpeted floor
	set(value):
		is_step = value
		_rebuild()

var _shape: CollisionShape2D
var _occluder: LightOccluder2D

func _ready():
	_shape = CollisionShape2D.new()
	_shape.shape = RectangleShape2D.new()
	_shape.one_way_collision = true
	add_child(_shape)
	_occluder = LightOccluder2D.new()
	_occluder.occluder = OccluderPolygon2D.new()
	add_child(_occluder)
	_rebuild()

func _rebuild():
	queue_redraw()
	if _shape == null:
		return
	var h := 26.0 if is_step else 40.0
	_shape.shape.size = Vector2(width, 16)
	_shape.position = Vector2(0, 8)
	# only the underside casts a shadow, so the light still falls on the top and front
	_occluder.occluder.polygon = PackedVector2Array([
		Vector2(-width / 2, h - 2), Vector2(width / 2, h - 2),
		Vector2(width / 2, h), Vector2(-width / 2, h)])

func _draw():
	var tex: Texture2D = STEP_TEX if is_step else FLOOR_TEX
	var ts := tex.get_size()
	var cap := 28.0 if is_step else 26.0        # end caps, in texture pixels
	var h := ts.y * TEX_SCALE
	var c := cap * TEX_SCALE
	draw_texture_rect_region(tex, Rect2(-width / 2, 0, c, h), Rect2(0, 0, cap, ts.y))
	draw_texture_rect_region(tex, Rect2(width / 2 - c, 0, c, h), Rect2(ts.x - cap, 0, cap, ts.y))
	# repeat the middle instead of stretching it
	var x := -width / 2 + c
	var mid := ts.x - cap * 2.0
	while x < width / 2 - c - 0.01:
		var w := minf(mid * TEX_SCALE, width / 2 - c - x)
		draw_texture_rect_region(tex, Rect2(x, 0, w, h), Rect2(cap, 0, w / TEX_SCALE, ts.y))
		x += w
