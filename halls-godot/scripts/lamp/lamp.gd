extends Node2D
# THE LAMP: an industrial desk lamp that rides on rails (see lamp_rails.gd).
#   stage 1  IDLE       pale light, slow patrol
#   stage 2  SEARCHING  yellow light, investigates the last place it saw or heard you
#   stage 3  AGGRO      red light, chases you. Staying in the light for lock_time = death
# OVERCLOCK is driven by overclock_modifier.gd, DEAD by lamp_boss_room.gd.

signal state_changed(new_state: int)

enum State { OFF, IDLE, SEARCHING, AGGRO, OVERCLOCK, DEAD }

@export_group("Movement (room units per second)")
@export var idle_speed := 160.0
@export var search_speed := 280.0
@export var aggro_speed := 460.0
@export_range(0.0, 1.0) var aggro_follow := 0.9   # how fast it keeps moving while you're in its light
@export var chase_speed := 560.0           # right after a plug is pulled
@export_group("Sight")
@export var idle_range := 600.0
@export var search_range := 800.0
@export var aggro_range := 900.0
@export var cone_half_angle := 15.0        # degrees; the light texture is drawn for ~16
@export var aggro_turn_speed := 140.0      # degrees per second: lower = easier to outrun up close
@export_group("Timing (seconds)")
@export var idle_notice_time := 0.35       # in the pale light -> yellow
@export var search_notice_time := 0.6      # in the yellow light -> red
@export var lock_time := 1.1               # in the red light -> death
@export var lose_time := 4.0               # red: how long it looks around where it lost you -> back to yellow
@export_range(0.0, 1.0) var patrol_near_player := 0.35   # chance an idle patrol drifts toward your part of the room
@export var guess_error := 600.0           # when it searches by itself: how far off its guess can be
@export var search_duration := 12.0         # yellow without finding you -> back to idle
@export var idle_duration := Vector2(8.0, 13.0)   # it starts searching by itself after this
@export var chase_time := 5.0              # how long it rushes (chase_speed) after a plug is pulled
@export_group("Neck")
@export var neck_short := 45.0
@export var neck_long := 165.0

const COLOR_IDLE := Color(0.75, 0.85, 1.0)
const COLOR_SEARCH := Color(1.0, 0.78, 0.2)
const COLOR_AGGRO := Color(1.0, 0.1, 0.06)
const COLOR_OVERCLOCK := Color(1.0, 0.95, 0.75)
const CONE_LENGTH := 1024.0                # size of light_cone.png
const FLICKER_TIME := 0.6
const WALL_MASK := 1

var room = null                 # lamp_boss_room.gd, set by the room
var player = null
var state: int = State.OFF
var time := 0.0
var state_time := 0.0           # seconds left before IDLE/SEARCHING gives up
var suspicion := 0.0            # 0 -> 1, fills while you're in the pale/yellow light
var lock := 0.0                 # seconds spent in the red light
var lost := 0.0                 # seconds since it last saw you
var chase_left := 0.0
var last_velocity := Vector2.ZERO
var reached := false           # red: it got to the place where it expected you
var looked := 0.0              # red: seconds spent looking around there
var last_known := Vector2.ZERO
var seeing := false
var unseen_time := 99.0         # seconds since you were last in its light
var route := PackedVector2Array()
var retarget := 0.0
var flicker_left := 0.0
var flicker_tick := 0.0
var flicker_on := true
var aim := PI / 2               # where the head points (radians, PI/2 = down)
var neck_dir := PI / 2
var neck_length := 45.0
var look_range := 0.0
var light_color := COLOR_IDLE
var energy := 0.0

@onready var neck = $Neck
@onready var head: Node2D = $Head
@onready var cone: PointLight2D = $Head/Cone
@onready var glow: PointLight2D = $Head/Glow
@onready var bulb: Sprite2D = $Head/Bulb
@onready var hum: AudioStreamPlayer2D = $Hum
@onready var rail_sound: AudioStreamPlayer2D = $RailSound
@onready var lock_sound: AudioStreamPlayer = $LockSound

func _ready():
	# the loops restart by themselves, whatever the import settings are
	for loop in [hum, rail_sound, lock_sound]:
		loop.finished.connect(loop.play)
	_update_head()
	_update_light(0.0)

func start():
	position = room.rails.closest(position)
	hum.play()
	rail_sound.play()
	set_state(State.IDLE)

# ---------- STATES ----------

func set_state(new_state: int):
	if state == new_state or state == State.DEAD:
		return
	state = new_state
	suspicion = 0.0
	lock = 0.0
	lost = 0.0
	looked = 0.0
	reached = false
	last_velocity = Vector2.ZERO
	retarget = 0.0
	route.clear()
	flicker_left = FLICKER_TIME
	match state:
		State.IDLE:
			state_time = randf_range(idle_duration.x, idle_duration.y)
			$CueIdle.play()
		State.SEARCHING:
			state_time = search_duration
			$CueSearch.play()
		State.AGGRO:
			$CueAggro.play()
		State.DEAD:
			seeing = false
			for loop in [hum, rail_sound, lock_sound]:
				loop.finished.disconnect(loop.play)
				loop.stop()
			$PowerDown.play()
	if state != State.AGGRO:
		chase_left = 0.0
		if lock_sound.playing:
			lock_sound.stop()
	state_changed.emit(state)

# Something made a noise (a plug being pulled, a laughing minion)
func hear(pos: Vector2):
	if state != State.IDLE and state != State.SEARCHING:
		return
	last_known = pos
	state_time = search_duration
	retarget = 0.0
	route.clear()
	set_state(State.SEARCHING)

# A plug was pulled: it rushes to that place. It felt the plug, it doesn't know where you are now
func hunt(pos: Vector2):
	if state == State.DEAD or state == State.OVERCLOCK:
		return
	set_state(State.AGGRO)
	last_known = pos
	chase_left = chase_time

func _process(delta):
	if room == null or get_tree().paused:
		return
	if gameManager.is_dying:
		_silence()
		return
	time += delta
	_update_light(delta)

func _physics_process(delta):
	if room == null or state == State.OFF or gameManager.is_dying:
		return
	if state == State.DEAD:
		# the neck goes limp
		neck_dir = lerp_angle(neck_dir, PI / 2, 1.0 - exp(-5.0 * delta))
		neck_length = lerpf(neck_length, neck_long, 1.0 - exp(-4.0 * delta))
		aim = lerp_angle(aim, PI / 2, 1.0 - exp(-4.0 * delta))
		_update_head()
		return

	seeing = state != State.OVERCLOCK and _can_see_player()
	unseen_time = 0.0 if seeing else unseen_time + delta
	var speed := 0.0
	match state:
		State.IDLE: speed = _think_idle(delta)
		State.SEARCHING: speed = _think_searching(delta)
		State.AGGRO: speed = _think_aggro(delta)
		State.OVERCLOCK: speed = 0.0
	if gameManager.is_dying:
		return
	var moved := _move(speed * delta)
	rail_sound.volume_db = lerpf(rail_sound.volume_db, -4.0 + room.effects_volume_db if moved > 0.5 else -60.0, 1.0 - exp(-8.0 * delta))
	_aim_head(delta)

func _think_idle(delta) -> float:
	# while you're hidden it never starts searching by itself
	var hidden: bool = room.is_player_hidden()
	if not hidden:
		state_time -= delta
	suspicion = _fill(suspicion, seeing, idle_notice_time, delta)
	if suspicion >= 1.0 or state_time <= 0.0:
		# searching on its own: it checks somewhere around you, not exactly where you are
		last_known = _player_pos() + (Vector2.ZERO if seeing else Vector2(randf_range(-guess_error, guess_error), 0))
		set_state(State.SEARCHING)
		return 0.0
	if route.is_empty():
		# mostly patrols the part of the room you're in
		var goal: Vector2 = room.rails.random_point()
		var near := PackedVector2Array()
		for p in room.rails.points_near(_player_pos(), 1100.0):
			# not right above you: only somewhere around
			if absf(p.x - _player_pos().x) > 250.0:
				near.append(p)
		if randf() < patrol_near_player and not near.is_empty():
			goal = near[randi() % near.size()]
		route = room.rails.path(position, goal)
	return idle_speed

func _think_searching(delta) -> float:
	state_time -= delta
	suspicion = _fill(suspicion, seeing, search_notice_time, delta)
	if seeing:
		last_known = _player_pos()
		state_time = maxf(state_time, 3.0)
	if suspicion >= 1.0:
		set_state(State.AGGRO)
		return 0.0
	if state_time <= 0.0:
		set_state(State.IDLE)
		return 0.0
	retarget -= delta
	if route.is_empty() or (seeing and retarget <= 0.0):
		if retarget <= 0.0:
			# first go where it can see that place, then look around it
			var goal := _best_view(last_known)
			if goal.distance_to(position) < 50.0 and not seeing:
				var around: PackedVector2Array = room.rails.points_near(last_known, 650.0)
				if not around.is_empty():
					goal = around[randi() % around.size()]
			route = room.rails.path(position, goal)
			retarget = 1.0
	return search_speed * (0.35 if seeing else 1.0)

func _think_aggro(delta) -> float:
	chase_left = maxf(chase_left - delta, 0.0)
	if seeing:
		last_known = _player_pos()
		last_velocity = player.velocity / room.scale.x
		lost = 0.0
		looked = 0.0
		reached = false
		chase_left = 0.0
		lock += delta
		if lock >= lock_time:
			_kill()
			return 0.0
	else:
		lock = maxf(lock - delta * 1.5, 0.0)
		lost += delta
		# it expects you to keep going the way you were going, but only for a moment
		if lost < 0.6 and chase_left <= 0.0:
			last_known += last_velocity * delta
		# it only starts to give up once it got there and looked around
		if reached:
			looked += delta
		if looked >= lose_time or lost >= 14.0:
			set_state(State.SEARCHING)
			return 0.0
	# the whine rises as it locks on
	if lock > 0.0:
		if not lock_sound.playing:
			lock_sound.play()
		lock_sound.pitch_scale = lerpf(0.8, 2.0, lock / lock_time)
	elif lock_sound.playing:
		lock_sound.stop()
	retarget -= delta
	if seeing or lost < 1.0:
		if retarget <= 0.0:
			retarget = 0.35
			route = room.rails.path(position, _best_view(last_known))
	elif route.is_empty() and retarget <= 0.0:
		# nothing here: look at the same place from somewhere else, never just wait
		reached = true
		retarget = 0.45
		var others := []
		for p in room.rails.points_near(last_known, 620.0):
			if p.distance_to(position) > 160.0 and _clear(p + Vector2(0, neck_short), last_known):
				others.append(p)
		if not others.is_empty():
			route = room.rails.path(position, others.pick_random())
	if seeing:
		return aggro_speed * aggro_follow
	return chase_speed if chase_left > 0.0 else aggro_speed

func _fill(value: float, filling: bool, seconds: float, delta: float) -> float:
	return clampf(value + (delta / seconds if filling else -delta / (seconds * 2.0)), 0.0, 1.0)

func _kill():
	if gameManager.damage_player(gameManager.LETHAL_DAMAGE, "Lamp", true):
		_silence()
	else:
		set_state(State.SEARCHING)      # invincible mode

func _silence():
	for s in [hum, rail_sound, lock_sound]:
		if s.finished.is_connected(s.play):
			s.finished.disconnect(s.play)
		s.stop()

# ---------- SIGHT ----------

func _player_pos() -> Vector2:
	return room.to_local(player.global_position)

func current_range() -> float:
	match state:
		State.IDLE: return idle_range
		State.SEARCHING: return search_range
		State.AGGRO: return aggro_range
	return 0.0

func _can_see_player() -> bool:
	if flicker_left > 0.0 or not is_instance_valid(player) or room.is_player_hidden():
		return false
	var origin := position + head.position
	var reach := current_range()
	# head, body and feet: seeing any of them is enough
	for y in ([-8.0, 40.0] if player.is_crouching else [-45.0, 0.0, 40.0]):
		var p := _player_pos() + Vector2(0, y)
		var to := p - origin
		if to.length() > reach or absf(angle_difference(aim, to.angle())) > deg_to_rad(cone_half_angle):
			continue
		if _clear(origin, p):
			return true
	return false

# no platform between two points of the room?
func _clear(from: Vector2, to: Vector2) -> bool:
	var query := PhysicsRayQueryParameters2D.create(room.to_global(from), room.to_global(to), WALL_MASK)
	query.exclude = [player.get_rid()]
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

# the rail point with the best view of a place
func _best_view(target: Vector2) -> Vector2:
	var best: Vector2 = room.rails.closest(target)
	var best_score := best.distance_to(target) + 600.0
	for p in room.rails.points_near(target, 680.0):
		var d: float = p.distance_to(target)
		var score: float = absf(d - 300.0) + p.distance_to(position) * 0.15
		if p.y > target.y - 60.0:
			score += 400.0                      # it wants to look down on you
		if score >= best_score or not _clear(p + Vector2(0, neck_short), target):
			continue
		# the head hangs lower and leans toward you when red: that spot needs a free view too
		var lean := Vector2.from_angle(clampf((target - p).angle(), deg_to_rad(35.0), deg_to_rad(145.0)))
		if not _clear(p + Vector2(0, 14) + lean * neck_long * 0.8, target):
			score += 250.0
		if score < best_score:
			best = p
			best_score = score
	return best

# ---------- MOVEMENT ----------

func _move(distance: float) -> float:
	var left := distance
	while left > 0.0 and not route.is_empty():
		var to := route[0] - position
		if to.length() <= left:
			position = route[0]
			left -= to.length()
			route.remove_at(0)
		else:
			position += to.normalized() * left
			left = 0.0
	return (distance - left) / maxf(get_physics_process_delta_time(), 0.001)

func _aim_head(delta):
	var target := PI / 2
	var turn := deg_to_rad(60.0)
	var stretch := neck_short
	match state:
		State.IDLE:
			target = PI / 2 + sin(time * 0.8) * deg_to_rad(38.0)
			stretch = neck_short + 15.0 * sin(time * 0.6)
		State.SEARCHING:
			var base := (last_known - position - head.position).angle()
			if position.distance_to(last_known) > 700.0:
				base = PI / 2
			target = base + sin(time * 2.2) * deg_to_rad(8.0 if seeing else 34.0)
			turn = deg_to_rad(110.0)
			stretch = lerpf(neck_short, neck_long, 0.45)
		State.AGGRO:
			target = (last_known - position - head.position).angle()
			if not seeing and lost > 0.6:
				target += sin(time * 4.0) * deg_to_rad(26.0)      # looks around for you
			turn = deg_to_rad(aggro_turn_speed)
			stretch = neck_long
		State.OVERCLOCK:
			target = PI / 2 + sin(time * 30.0) * 0.12
			turn = 20.0
			stretch = neck_long * 0.5
	aim = rotate_toward(aim, target, turn * delta)

	# the neck leans toward the target, but never far from hanging down
	var lean := clampf(angle_difference(PI / 2, target), -deg_to_rad(55.0), deg_to_rad(55.0))
	neck_dir = lerp_angle(neck_dir, PI / 2 + lean, 1.0 - exp(-3.0 * delta))
	# don't push the head through a platform
	var dir := Vector2.from_angle(neck_dir)
	var query := PhysicsRayQueryParameters2D.create(global_position, room.to_global(position + dir * (stretch + 45.0)), WALL_MASK)
	query.exclude = [player.get_rid()]
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit:
		stretch = clampf(room.to_local(hit.position).distance_to(position) - 45.0, 20.0, stretch)
	neck_length = lerpf(neck_length, stretch, 1.0 - exp(-4.0 * delta))
	_update_head()

func _update_head():
	head.position = Vector2(0, 14) + Vector2.from_angle(neck_dir) * neck_length
	head.rotation = aim
	$Head/Shade.flip_v = absf(angle_difference(0.0, aim)) > PI / 2
	neck.set_tip(head.position - neck.position)

# ---------- LIGHT ----------

func _update_light(delta):
	var target_color := COLOR_IDLE
	var target_energy := 0.0
	match state:
		State.IDLE:
			target_energy = 0.9
		State.SEARCHING:
			target_color = COLOR_SEARCH
			target_energy = 1.5
		State.AGGRO:
			# burns brighter as it locks on
			var k := clampf(lock / lock_time, 0.0, 1.0)
			target_color = COLOR_AGGRO.lerp(Color(1.0, 0.75, 0.65), k * k)
			target_energy = 2.0 + 2.0 * k
		State.OVERCLOCK:
			target_color = COLOR_OVERCLOCK
			target_energy = 2.0
	if target_energy > 0.0:
		light_color = light_color.lerp(target_color, 1.0 - exp(-10.0 * delta))
		if current_range() > 0.0:
			look_range = lerpf(look_range, current_range(), 1.0 - exp(-10.0 * delta))
	energy = lerpf(energy, target_energy, 1.0 - exp(-9.0 * delta))

	# the light flickers between two stages
	var shown := energy
	if flicker_left > 0.0:
		flicker_left -= delta
		if gameManager.reduce_flashing:
			shown *= 0.35                       # one soft dip instead of flicker
		else:
			flicker_tick -= delta
			if flicker_tick <= 0.0:
				flicker_on = not flicker_on
				flicker_tick = randf_range(0.03, 0.11)
			shown *= 1.0 if flicker_on else 0.06
	cone.energy = shown
	cone.color = light_color
	cone.texture_scale = maxf(look_range, 50.0) / CONE_LENGTH
	cone.offset = Vector2(maxf(look_range, 50.0) / 2.0, 0)      # the tip stays on the bulb
	glow.energy = shown * 0.6
	glow.color = light_color
	var lit := clampf(shown / 1.2, 0.0, 1.0)
	bulb.modulate = Color(0.2, 0.18, 0.16).lerp(light_color.lerp(Color.WHITE, 0.35), lit)
	hum.pitch_scale = lerpf(hum.pitch_scale, 1.0 + energy * 0.18, 1.0 - exp(-4.0 * delta))
