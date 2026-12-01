extends Button
var item
@onready var number_label = $NumberLabel
@onready var charge_bar = $ChargeBar

func setup(new_item: Dictionary, number: int) -> void:
	item = new_item
	icon = item["icon"]
	number_label.text = str(number)
	update_charge()

func _process(_delta: float) -> void:
	update_charge()

# shows the bar only for items that have a charge
func update_charge() -> void:
	if item == null:
		return
	var charge = gameManager.get_item_charge(item["id"])
	charge_bar.visible = charge >= 0.0
	if charge >= 0.0:
		charge_bar.value = charge * 100.0
		# optional: turn the bar red when it's nearly empty
		charge_bar.modulate = Color(1, 0.3, 0.3) if charge < 0.2 else Color.WHITE

func _pressed() -> void:
	activate()

func activate() -> void:
	match item["id"]:
		"flashlight":
			gameManager.flashlight_pressed.emit()
