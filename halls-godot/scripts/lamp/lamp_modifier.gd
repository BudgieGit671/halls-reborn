extends Node
# Base for the things that make the fight harder after each plug.
# To add one: make a script that extends this file, then add it to `modifiers`
# on the LampBossRoom node. Modifier 1 starts after the first plug, 2 after the second...

var room = null       # lamp_boss_room.gd: gives you room.lamp, room.player, room.rails...

func start():
	pass

func stop():          # the Lamp was beaten
	pass
