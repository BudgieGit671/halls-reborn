extends Node2D
@onready var prompt = $Prompt
var player_inside = false
var hiding_cooldown = false
var hidden_here = false      # NEW: true only in the closet the player actually entered
var tween: Tween

# false = no Stash in this closet: you can hide for as long as you want.
# The Lamp's room turns it off, its laughing minions do that job there.
@export var stash_enabled := true

# Stash state
var stash_timer := 0.0
var stash_time := 8.0        # how long you may hide this time
var next_flash := 0.0
var warning_started := false
var locked_out := false
var bursting := false
var ring_tween: Tween

func _ready():
	prompt.visible = false

func place_prompt():
	PromptUtil.lift(prompt, self)

func _on_interact_zone_body_entered(body):
	if body.is_in_group("player"):
		player_inside = true
		# FIX: no prompt while locked out (start_lockout() shows it again when it ends)
		if locked_out:
			return
		prompt.visible = true if gameManager.indicators_disabled == false else false
		start_pulse()

func _on_interact_zone_body_exited(body):
	if body.is_in_group("player"):
		player_inside = false
		prompt.visible = false
		stop_pulse()

func _input(event):
	if not event.is_action_pressed("interact"):
		return
	var player = get_tree().get_first_node_in_group("player")
	if player == null or hiding_cooldown:
		return

	if hidden_here:
		# only the closet you're inside can let you out
		exit_closet(player)
	# FIX: added "not locked_out". start_lockout() set the flag after an eviction or a late
	# exit, but nothing ever checked it, so the closet could be re-entered right away.
	# Now it really stays closed for STASH_LOCKOUT seconds.
	elif player_inside and not locked_out and not player.is_hiding and not player.velocity.y:
		enter_closet(player)

func enter_closet(player):
	if gameManager.still_active and gameManager.still_trap_closet == self:
		$ClosetIn.play()
		if gameManager.damage_player(gameManager.LETHAL_DAMAGE, "Still", true):
			return
	hiding_cooldown = true
	hidden_here = true
	stash_time = randf_range(gameManager.STASH_MIN_TIME, gameManager.STASH_MAX_TIME)
	stash_timer = 0.0
	warning_started = false
	print("entering closet!")
	$ClosetIn.play()
	player.set_hidden(true)
	await get_tree().create_timer(0.5).timeout
	hiding_cooldown = false

func exit_closet(player):
	# how close to eviction were we? (must be measured before the timer resets)
	var late = (stash_time - stash_timer) <= gameManager.STASH_LATE_EXIT_WINDOW

	hiding_cooldown = true
	hidden_here = false
	stash_timer = 0.0
	warning_started = false
	hide_flash()
	restore_dim()
	fade_ringing()
	$ClosetOut.play()
	player.set_hidden(false)
	
	if gameManager.still_active and gameManager.still_exit_punish:
		gameManager.still_exit_punish = false
		gameManager.damage_player(gameManager.STILL_EXIT_DAMAGE, "Still", false)

	if late:
		# escaped, but not cleanly
		player.stun(gameManager.STASH_LATE_EXIT_STUN)
		start_lockout()

	await get_tree().create_timer(0.5).timeout
	hiding_cooldown = false

# ---------- STASH ----------

func _process(delta):
	if not hidden_here:
		$StashWarning.stop()
		return                                  # the ringing fades out on its own now
	if not stash_enabled:
		return                                  # the timer never runs, so no dimming and no eviction
	stash_timer += delta
	# the screen gets darker as the time limit runs out
	var d = clamp((stash_timer / stash_time - gameManager.STASH_DIM_START) / (1.0 - gameManager.STASH_DIM_START), 0.0, 1.0)
	set_dim(pow(d, 1.5) * gameManager.STASH_MAX_DIM)
	var warn_start = stash_time - gameManager.STASH_WARN_DURATION
	if stash_timer >= warn_start:
		if not warning_started:
			warning_started = true
			next_flash = 0.0   # first flash happens right away
			$StashWarning.play()
			start_ringing()
			shake()

		# 0.0 at the start of the warning, 1.0 at the moment of eviction
		var p = clamp((stash_timer - warn_start) / gameManager.STASH_WARN_DURATION, 0.0, 1.0)
		$StashWarnRinging.volume_db = lerp(gameManager.STASH_RING_MIN_DB, gameManager.STASH_RING_MAX_DB, p)

		next_flash -= delta
		if next_flash <= 0.0:
			do_flash(p)
			shake()
			var average = lerp(gameManager.STASH_FLASH_START, gameManager.STASH_FLASH_END, p)
			next_flash = average * randf_range(0.6, 1.4)
			if gameManager.reduce_flashing:
				next_flash = max(next_flash, gameManager.STASH_REDUCED_MIN_GAP)

	if stash_timer >= stash_time:
		evict()

	if stash_timer >= stash_time:
		evict()

func do_flash(p: float):
	if bursting:
		return                      # never overlap two bursts
	flash_once(p)

	# late in the warning, a flash can stutter into several quick ones
	if gameManager.reduce_flashing or p < gameManager.STASH_BURST_START:
		return
	bursting = true
	var extra = randi_range(1, 1 + int(p * 3))
	for i in extra:
		await get_tree().create_timer(randf_range(0.04, 0.1)).timeout
		if not hidden_here:
			break
		flash_once(p)
	bursting = false

func flash_once(p: float):
	var world = get_tree().current_scene
	if world.has_method("flash_get_out"):
		world.flash_get_out(p)
	if has_node("StashFlashSound"):
		var s = $StashFlashSound
		s.pitch_scale = randf_range(0.8, 1.2) * lerp(1.0, 1.5, p)
		s.volume_db = lerp(-14.0, 0.0, p)
		s.play()

func hide_flash():
	var world = get_tree().current_scene
	if world.has_method("hide_get_out"):
		world.hide_get_out()

func shake():
	var base = position
	var t = create_tween()
	for i in 6:
		t.tween_property(self, "position", base + Vector2(randf_range(-3, 3), 0), 0.05)
	t.tween_property(self, "position", base, 0.05)

func evict():
	var player = get_tree().get_first_node_in_group("player")
	if player == null or gameManager.is_dying:
		return
	hidden_here = false
	stash_timer = 0.0
	warning_started = false
	hide_flash()
	restore_dim()
	$StashEvict.play()
	var killed = gameManager.damage_player(gameManager.STASH_DAMAGE, "Stash", gameManager.STASH_KILLS)
	if killed:
		$StashWarnRinging.stop()      # no fade when it ends in a jumpscare
		return

	fade_ringing()
	player.set_hidden(false)
	player.stun(gameManager.STASH_STUN)
	start_lockout()

	fade_ringing()
	player.set_hidden(false)
	player.stun(gameManager.STASH_STUN)
	start_lockout()

func start_ringing():
	if ring_tween:
		ring_tween.kill()                       # cancel any fade still running
	$StashWarnRinging.volume_db = gameManager.STASH_RING_MIN_DB
	$StashWarnRinging.play()

func fade_ringing():
	if not $StashWarnRinging.playing:
		return
	if ring_tween:
		ring_tween.kill()
	ring_tween = create_tween()
	ring_tween.tween_property($StashWarnRinging, "volume_db", -60.0, gameManager.STASH_RING_FADE)
	ring_tween.tween_callback($StashWarnRinging.stop)

# the closet can't be entered for a few seconds after an eviction
func start_lockout():
	locked_out = true
	prompt.visible = false
	stop_pulse()
	await get_tree().create_timer(gameManager.STASH_LOCKOUT).timeout
	locked_out = false
	if player_inside:
		prompt.visible = true if gameManager.indicators_disabled == false else false
		start_pulse()

func set_dim(amount: float):
	var world = get_tree().current_scene
	if world.has_method("set_stash_dim"):
		world.set_stash_dim(amount)

func restore_dim():
	var world = get_tree().current_scene
	if world.has_method("fade_stash_dim_to"):
		world.fade_stash_dim_to(0.0, 1)

func start_pulse():
	if gameManager.indicators_disabled:
		return
	if tween:
		tween.kill()
	tween = create_tween()
	tween.set_loops()
	tween.tween_property(prompt, "modulate:a", 0.0, 0.6)
	tween.tween_property(prompt, "modulate:a", 1.0, 0.6)

func stop_pulse():
	if gameManager.indicators_disabled:
		return
	if tween:
		tween.kill()
	prompt.modulate.a = 1.0
