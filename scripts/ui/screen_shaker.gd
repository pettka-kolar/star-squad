# res://scripts/ui/screen_shaker.gd
# Container-safe quadratic trauma screen-shake helper for Project Star Squad.
# Always target a non-Container-parented Control (e.g. MissionScreen/MarginContainer under a plain Control).
class_name ScreenShaker
extends Node

@export var max_offset: Vector2 = Vector2(10.0, 10.0)
@export var decay_rate: float = 2.6

var trauma: float = 0.0
var base_position: Vector2 = Vector2.ZERO
# -1 = defer to AudioManager.screen_shake_enabled, 0 = force off, 1 = force on (tests)
var enabled_override: int = -1

var _target: Control = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func _exit_tree() -> void:
	reset()


func set_target(target: Control, rng: RandomNumberGenerator = null, use_current_pos: bool = true) -> void:
	_target = target
	if _target != null:
		base_position = _target.position if use_current_pos else Vector2.ZERO
	if rng != null:
		_rng = rng


func add_trauma(amount: float) -> void:
	if not _is_shake_enabled():
		trauma = 0.0
		if _target != null:
			_target.position = base_position
		return
	trauma = clampf(trauma + amount, 0.0, 1.0)


func step(delta: float) -> void:
	if _target == null:
		return
	if not _is_shake_enabled():
		reset()
		return
	if trauma <= 0.0:
		if _target.position != base_position:
			_target.position = base_position
		return

	var intensity: float = trauma * trauma
	var ox: float = _rng.randf_range(-1.0, 1.0) * max_offset.x * intensity
	var oy: float = _rng.randf_range(-1.0, 1.0) * max_offset.y * intensity
	_target.position = base_position + Vector2(ox, oy)
	trauma = maxf(0.0, trauma - decay_rate * delta)
	if trauma <= 0.0001:
		trauma = 0.0
		_target.position = base_position


func reset() -> void:
	trauma = 0.0
	if _target != null:
		_target.position = base_position


func _process(delta: float) -> void:
	if trauma > 0.0:
		step(delta)


func _is_shake_enabled() -> bool:
	if enabled_override == 0:
		return false
	if enabled_override == 1:
		return true
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var am: Node = (ml as SceneTree).root.get_node_or_null("AudioManager")
		if am != null:
			return bool(am.get("screen_shake_enabled"))
	return true
