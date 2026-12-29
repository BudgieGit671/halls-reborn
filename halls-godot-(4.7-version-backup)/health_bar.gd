extends ProgressBar

var tween: Tween

func _ready():
	min_value = 0
	max_value = gameManager.MAX_HP
	show_percentage = false
	value = gameManager.hp
	gameManager.hp_changed.connect(_on_hp_changed)

func _on_hp_changed(new_hp: int, old_hp: int):
	if tween:
		tween.kill()
	tween = create_tween()
	tween.tween_property(self, "value", new_hp, 0.4)       # the bar slides to the new value
	if new_hp < old_hp:
		modulate = Color(1.0, 0.4, 0.4)                    # brief red flash when hurt
		tween.parallel().tween_property(self, "modulate", Color.WHITE, 0.6)
