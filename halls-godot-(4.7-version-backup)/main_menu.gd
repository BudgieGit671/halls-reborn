extends Node2D
@export var thunder_sounds: Array[AudioStream] = []
@export var menu_music: AudioStream
@onready var flash: ColorRect = $Flash
@onready var thunder: AudioStreamPlayer = $ThunderSounds
@onready var rain_particles: GPUParticles2D = $RainParticles

@onready var main_menu: Control = $MainMenu
@onready var settings_menu: Control = $SettingsMenu
@onready var trans_blocker: ColorRect = $TransBlocker
@onready var title: TextureRect = $Title


var transitioning: bool = false
var _last_index := -1
func _ready() -> void:
	gameManager.play_music(menu_music)
	
	title.visible = true
	title.modulate.a = 1.0
	
	main_menu.visible = true
	main_menu.modulate.a = 1.0
	
	settings_menu.visible = false
	settings_menu.modulate.a = 1.0
	
	trans_blocker.visible = false
	transitioning = false
	
	flash.visible = true
	flash.modulate.a = 0.0
	
	$SettingsMenu/VBoxContainer/Invincible.button_pressed = gameManager.invincible
	$SettingsMenu/VBoxContainer/Jumpscares.button_pressed = gameManager.jumpscares_disabled
	$SettingsMenu/VBoxContainer/Interactions.button_pressed = gameManager.indicators_disabled
	$SettingsMenu/VBoxContainer/ReduceFlashing.button_pressed = gameManager.reduce_flashing
	$SettingsMenu/VBoxContainer/ToggleCrouch.button_pressed = gameManager.toggle_crouch
	_thunder_loop()

func _process(delta: float) -> void:
	pass

func _thunder_loop() -> void:
	while true:
		await get_tree().create_timer(randf_range(10.0, 20.0)).timeout
		_strike()

func _strike() -> void:
	var tween := create_tween()
	tween.tween_property(flash, "modulate:a", 0.7, 0.04)
	tween.tween_property(flash, "modulate:a", 0.1, 0.06)
	tween.tween_property(flash, "modulate:a", 1.0, 0.03)
	tween.tween_property(flash, "modulate:a", 0.0, 0.6).set_trans(Tween.TRANS_QUAD)

	_pick_random_sound()
	thunder.pitch_scale = randf_range(0.9, 1.1)
	thunder.volume_db = randf_range(0.0, 5.0)
	
	await get_tree().create_timer(randf_range(0.2, 0.8)).timeout
	thunder.play()

func _pick_random_sound() -> void:
	if thunder_sounds.is_empty():
		return
	var index := randi() % thunder_sounds.size()
	# Avoid playing the same sound twice in a row
	if thunder_sounds.size() > 1:
		while index == _last_index:
			index = randi() % thunder_sounds.size()
	_last_index = index
	thunder.stream = thunder_sounds[index]


func show_main_menu() -> void:
	if transitioning:
		return

	transitioning = true

	trans_blocker.visible = true
	title.visible = true
	main_menu.visible = true

	main_menu.modulate.a = 0.0
	title.modulate.a = 0.0

	var tween = get_tree().create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_CUBIC)
	tween.set_ease(Tween.EASE_IN_OUT)

	tween.tween_property(settings_menu, "modulate:a", 0.0, 0.5)
	await tween.finished
	
	var fade_in = get_tree().create_tween()
	fade_in.tween_property(title, "modulate:a", 1.0, 0.5)
	fade_in.tween_property(main_menu, "modulate:a", 1.0, 0.5)

	await fade_in.finished

	settings_menu.visible = false
	trans_blocker.visible = false
	transitioning = false


func show_settings_menu() -> void:
	if transitioning:
		return

	transitioning = true

	trans_blocker.visible = true

	settings_menu.visible = true
	settings_menu.modulate.a = 0.0

	var tween = get_tree().create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_CUBIC)
	tween.set_ease(Tween.EASE_IN_OUT)

	tween.tween_property(main_menu, "modulate:a", 0.0, 0.5)
	tween.tween_property(title, "modulate:a", 0.0, 0.5)
	await tween.finished
	
	var fade_in = get_tree().create_tween()
	fade_in.tween_property(settings_menu, "modulate:a", 1.0, 0.5)

	await fade_in.finished

	title.visible = false
	main_menu.visible = false
	
	trans_blocker.visible = false
	transitioning = false

# MAIN MENU

func _on_play_pressed() -> void:
	$ButtonPress.play()
	await $ButtonPress.finished
	$"MainMenu/Play".disabled = true  # prevent double clicks
	gameManager.fade_out_music(5.0)
	get_tree().change_scene_to_file("res://scenes/gui/loadingscreen.tscn")

func _on_credits_pressed() -> void:
	$ButtonPress.play()
	get_tree().change_scene_to_file("res://credits.tscn")

func _on_settings_pressed() -> void:
	$ButtonPress.play()
	show_settings_menu()

func _on_quit_pressed() -> void:
	$ButtonPress.play()
	gameManager.save_settings()
	await $ButtonPress.finished
	get_tree().quit()

# SETTINGS

func _on_back_pressed() -> void:
	$ButtonPress.play()
	show_main_menu()

func _on_invincible_toggled(toggled_on: bool) -> void:
	gameManager.invincible = toggled_on
	gameManager.save_settings()

func _on_jumpscares_toggled(toggled_on: bool) -> void:
	gameManager.jumpscares_disabled = toggled_on
	gameManager.save_settings()

func _on_interactions_toggled(toggled_on: bool) -> void:
	gameManager.indicators_disabled = toggled_on
	gameManager.save_settings()

func _on_reduce_flashing_toggled(toggled_on: bool) -> void:
	gameManager.reduce_flashing = toggled_on
	gameManager.save_settings()

func _on_toggle_crouch_toggled(toggled_on: bool) -> void:
	gameManager.toggle_crouch = toggled_on
	gameManager.save_settings()
