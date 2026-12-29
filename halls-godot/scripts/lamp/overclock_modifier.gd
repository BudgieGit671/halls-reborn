extends "res://scripts/lamp/lamp_modifier.gd"
# OVERCLOCK: the alarm sounds and the whole room lights up. After WARNING seconds
# the Lamp burns everything that isn't inside a closet. Covers don't help.

const FIRST_DELAY := 9.0
const REPEAT_DELAY := Vector2(24.0, 34.0)
const WARNING := 6.0                      # seconds to find a closet
const BLAST := 1.4                        # how long the deadly light lasts
const COLOR_WARNING := Color(0.8, 0.66, 0.46)
const COLOR_BLAST := Color(3.0, 2.8, 2.4)

enum Phase { WAITING, WARNING, BLAST }
var phase: int = Phase.WAITING
var left := 0.0
var active := false

func start():
	active = true
	left = FIRST_DELAY

func stop():
	active = false
	room.alarm.stop()

func _physics_process(delta):
	if not active or gameManager.is_dying:
		return
	left -= delta
	match phase:
		Phase.WAITING:
			if left <= 0.0 and _is_fair():
				phase = Phase.WARNING
				left = WARNING
				room.lamp.set_state(room.lamp.State.OVERCLOCK)
				room.set_darkness(COLOR_WARNING)
				room.alarm.play()
		Phase.WARNING:
			if left <= 0.0:
				phase = Phase.BLAST
				left = BLAST
				room.alarm.stop()
				room.blast.play()
				room.set_darkness(COLOR_BLAST)
		Phase.BLAST:
			if not room.player.is_hiding:
				if gameManager.damage_player(gameManager.LETHAL_DAMAGE, "Lamp", true):
					return
			if left <= 0.0:
				phase = Phase.WAITING
				left = randf_range(REPEAT_DELAY.x, REPEAT_DELAY.y)
				room.set_darkness(room.normal_darkness)
				room.lamp.set_state(room.lamp.State.IDLE)

# never while you can't react
func _is_fair() -> bool:
	var p = room.player
	return not p.is_stunned and room.lamp.state != room.lamp.State.AGGRO \
		and not room.is_pulling()
