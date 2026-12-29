extends Sprite2D
# Something to hide behind. It is drawn in FRONT of the player and has no collision:
# stand (or crouch) behind it and the Lamp can't see you. While it hides you it turns
# see-through, so you know that it works.
# It does NOT protect from the overclock, only a closet does.

@export var hide_width := 124.0    # how wide the hiding spot is (room units)

func show_hiding(hiding: bool, delta: float):
	self_modulate.a = move_toward(self_modulate.a, 0.55 if hiding else 1.0, delta * 4.0)

# pos = the player's position in the room's coordinates
func covers(pos: Vector2) -> bool:
	return absf(pos.x - position.x) < hide_width / 2.0 and absf(pos.y - position.y + 58.0) < 40.0
