extends Node2D
# Draws the extensible scissor neck between the carriage (0, 0) and the head.

const BARS := 4
const DARK := Color("2b2622")
const STEEL := Color("7b7269")
const STEEL_DARK := Color("57504a")
const BRASS := Color("8f7a45")
var tip := Vector2(0, 60)

func set_tip(value: Vector2):
	tip = value
	queue_redraw()

func _draw():
	var length := maxf(tip.length(), 1.0)
	var dir := tip / length
	var side := dir.orthogonal()
	# the bars keep their length, so the lattice gets narrower as it stretches
	var half := lerpf(26.0, 11.0, clampf((length - 40.0) / 130.0, 0.0, 1.0))
	var cable := PackedVector2Array()
	for i in 25:
		var t := i / 24.0
		cable.append(tip * t + side * sin(t * TAU * 5.0) * 7.0)
	draw_polyline(cable, DARK, 4.0, true)
	for pass_index in 2:
		for i in BARS:
			var a := tip * (float(i) / BARS)
			var b := tip * (float(i + 1) / BARS)
			for s in [-1.0, 1.0]:
				var color := DARK if pass_index == 0 else (STEEL if s > 0 else STEEL_DARK)
				draw_line(a + side * half * s, b - side * half * s, color, 10.0 if pass_index == 0 else 6.0, true)
	for i in BARS + 1:
		var p := tip * (float(i) / BARS)
		for s in [-1.0, 1.0]:
			draw_circle(p + side * half * s, 5.0, DARK)
			draw_circle(p + side * half * s, 2.5, BRASS)
	for i in BARS:
		draw_circle(tip * ((i + 0.5) / BARS), 4.0, BRASS)
