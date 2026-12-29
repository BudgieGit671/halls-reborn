extends "res://scripts/lamp/lamp_modifier.gd"
# Spawns the little balls that laugh when you stay in one place for too long.

const MINION := preload("res://scenes/lamp/lamp_minion.tscn")
const COUNT := 5
var minions := []

func start():
	var spots: Array = room.get_minion_spots()
	spots.shuffle()
	for i in COUNT:
		var minion = MINION.instantiate()
		minion.room = room
		minion.player = room.player
		minion.spots = spots
		minion.position = spots[i % spots.size()]
		room.add_child(minion)
		room.apply_volume(minion)
		minion.laughed.connect(room.give_away)
		minions.append(minion)

func stop():
	for minion in minions:
		if is_instance_valid(minion):
			minion.vanish()
	minions.clear()
