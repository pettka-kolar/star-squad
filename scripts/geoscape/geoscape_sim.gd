# res://scripts/geoscape/geoscape_sim.gd
# Pure real-time Geoscape simulation engine (GDD v1.1 Sections 2, 3, 5, 6, 7, 8).
# Driven strictly by explicit delta_hours and injectable RNG for deterministic headless tests.
class_name GeoscapeSim
extends RefCounted

enum Speed {
	PAUSED = 0,
	NORMAL = 1,
	FAST = 2,
	ULTRA = 4,
}

const MAX_SUBSTEP_HOURS: float = 0.5
const CONTACT_DIST: float = 0.028

const UFO_GOALS: Array[String] = [
	"scout",
	"harvest",
	"propaganda",
	"construct_outpost",
	"raid",
]

const UFO_TYPES: Dictionary = {
	"scout_saucer": {
		"speed": 0.034,
		"diff_mod": -4,
		"salvage_mult": 0.9,
		"min_tier": 1,
		"preferred_goals": ["scout"],
	},
	"harvester_barge": {
		"speed": 0.025,
		"diff_mod": 0,
		"salvage_mult": 1.1,
		"min_tier": 1,
		"preferred_goals": ["harvest"],
	},
	"comms_cruiser": {
		"speed": 0.029,
		"diff_mod": 4,
		"salvage_mult": 1.2,
		"min_tier": 1,
		"preferred_goals": ["propaganda"],
	},
	"raider_corvette": {
		"speed": 0.036,
		"diff_mod": 8,
		"salvage_mult": 1.4,
		"min_tier": 2,
		"preferred_goals": ["raid"],
	},
	"dreadnought_carrier": {
		"speed": 0.028,
		"diff_mod": 14,
		"salvage_mult": 1.8,
		"min_tier": 2,
		"preferred_goals": ["construct_outpost", "raid"],
	},
}

var state: RunState
var interception_resolver: InterceptionResolver
var base_ops: BaseOpsManager
var roster_manager: RosterManager
var auto_spawning_enabled: bool = true

var _data: Node
var _rng: RandomNumberGenerator
var _recovery_hour_accum: float = 0.0
var _ufos_downed_this_cycle: int = 0


func _init(run_state: RunState, game_data: Node = null, rng: RandomNumberGenerator = null) -> void:
	state = run_state
	_data = game_data
	if rng != null:
		_rng = rng
	else:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()
	interception_resolver = InterceptionResolver.new(game_data, _rng)
	base_ops = BaseOpsManager.new(game_data)
	roster_manager = RosterManager.new(game_data)


## Advances the simulation by delta_hours in small deterministic sub-steps (<= 0.5h).
## Returns an ordered array of structured event Dictionaries for UI logs & auto-pause triggers.
func advance_hours(delta_hours: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if delta_hours <= 0.0 or state == null or state.run_status != "active":
		return events

	var remaining: float = delta_hours
	while remaining > 0.0001:
		var step: float = minf(remaining, MAX_SUBSTEP_HOURS)
		remaining -= step
		state.game_hours += step
		state.funding_cycle_hours += step

		_tick_ufo_spawning(step, events)
		_tick_ufos(step, events)
		refresh_radar_detections(events)
		_tick_fighters(step, events)
		_tick_transports(step, events)
		_tick_transfers(step, events)
		_tick_mission_sites(step, events)
		_tick_facilities(step, events)
		var manuf_events: Array[Dictionary] = base_ops.tick_manufacturing(state, step)
		for mev: Dictionary in manuf_events:
			events.append(mev)
		_tick_hourly_recovery(step, events)

		if state.funding_cycle_hours >= state.funding_cycle_interval_hours:
			state.funding_cycle_hours -= state.funding_cycle_interval_hours
			_execute_funding_cycle(events)

		_check_end_conditions(events)

		# Stop advancing immediately on any auto-pause alert so UI reacts accurately
		if _contains_auto_pause(events):
			break

	return events


func spawn_ufo(
	goal: String = "scout",
	tier: int = 1,
	start_pos: Vector2 = Vector2(-1.0, -1.0),
	target_pos: Vector2 = Vector2(-1.0, -1.0),
	ufo_type: String = ""
) -> Dictionary:
	var uid: String = state.allocate_ufo_id()
	var actual_start: Vector2 = start_pos
	if actual_start.x < 0.0:
		var edge: int = _rng.randi_range(0, 3)
		match edge:
			0:
				actual_start = Vector2(0.02, _rng.randf_range(0.15, 0.80))
			1:
				actual_start = Vector2(0.98, _rng.randf_range(0.15, 0.80))
			2:
				actual_start = Vector2(_rng.randf_range(0.08, 0.92), 0.04)
			_:
				actual_start = Vector2(_rng.randf_range(0.08, 0.92), 0.94)

	var actual_target: Vector2 = target_pos
	var target_continent: String = ""
	if actual_target.x < 0.0:
		target_continent = RunState.CONTINENT_IDS[_rng.randi_range(0, RunState.CONTINENT_IDS.size() - 1)]
		var base_c: Vector2 = RunState.CONTINENT_CENTERS[target_continent] as Vector2
		actual_target = Vector2(
			clampf(base_c.x + _rng.randf_range(-0.04, 0.04), 0.06, 0.94),
			clampf(base_c.y + _rng.randf_range(-0.04, 0.04), 0.12, 0.86)
		)
	else:
		target_continent = RunState.find_continent_at(actual_target)
		if target_continent.is_empty():
			target_continent = "europe"

	var ufo_class_id: String = _pick_unlocked_ufo_class_id(goal, tier)
	var ufo_class: Dictionary = _data.call("get_ufo_class", ufo_class_id) as Dictionary if (_data != null and _data.has_method("get_ufo_class")) else {}
	var resolved_goal: String = goal
	if resolved_goal.is_empty():
		var a_goals: Array = ufo_class.get("allowed_goals", UFO_GOALS) as Array
		resolved_goal = str(a_goals[_rng.randi_range(0, a_goals.size() - 1)]) if not a_goals.is_empty() else "scout"
	var resolved_type: String = ufo_type if UFO_TYPES.has(ufo_type) else str(ufo_class.get("comic_ufo_type", _pick_ufo_type_for_goal(resolved_goal, tier)))
	if not UFO_TYPES.has(resolved_type):
		resolved_type = _pick_ufo_type_for_goal(resolved_goal, tier)
	var ufo_speed_mult: float = float(ufo_class.get("speed_multiplier", 1.0))
	var ufo_speed: float = 0.028 * ufo_speed_mult
	var grid_sz: int = clampi(int(ufo_class.get("grid_size", 5)), 5, 8)
	var max_ch_tier: int = clampi(int(ufo_class.get("max_challenge_tier", tier)), 1, 4)
	var ufo: Dictionary = {
		"id": uid,
		"ufo_class_id": ufo_class_id,
		"ufo_type": resolved_type,
		"goal": resolved_goal,
		"tier": clampi(tier, 1, 4),
		"grid_size": grid_sz,
		"max_challenge_tier": max_ch_tier,
		"pos": actual_start,
		"target_pos": actual_target,
		"continent_id": target_continent,
		"speed": ufo_speed,
		"detected": false,
		"engaged": false,
	}
	state.ufos.append(ufo)
	return ufo


func _pick_unlocked_ufo_class_id(goal: String, _tier: int) -> String:
	if _data == null or not _data.has_method("get_all_ufo_classes"):
		return "ufo_scout"
	var day: float = state.game_hours / 24.0
	var won: int = int(state.run_stats.get("missions_won", 0))
	var eligible: Array[Dictionary] = []
	for uc: Dictionary in _data.call("get_all_ufo_classes"):
		if day >= float(uc.get("unlock_day", 0)) or won >= int(uc.get("unlock_missions_won", 0)):
			eligible.append(uc)
	if eligible.is_empty():
		return "ufo_scout"
	var pool: Array[Dictionary] = eligible
	if not goal.is_empty():
		var goal_match: Array[Dictionary] = []
		for uc: Dictionary in eligible:
			if (uc.get("allowed_goals", []) as Array).has(goal):
				goal_match.append(uc)
		if not goal_match.is_empty():
			pool = goal_match
	# Sort ascending by unlock_day and weight heavily toward higher-tier UFO classes
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("unlock_day", 0)) < float(b.get("unlock_day", 0))
	)
	var total_weight: float = 0.0
	var weights: Array[float] = []
	for i: int in range(pool.size()):
		var w: float = 1.0 + (1.75 * float(i))
		weights.append(w)
		total_weight += w
	var pick: float = _rng.randf() * total_weight
	var acc: float = 0.0
	for i: int in range(pool.size()):
		acc += weights[i]
		if pick <= acc:
			return str(pool[i]["id"])
	return str(pool[pool.size() - 1]["id"])


func _pick_ufo_type_for_goal(goal: String, tier: int) -> String:
	var matching: Array[String] = []
	for raw_tid: Variant in UFO_TYPES:
		var tid: String = str(raw_tid)
		var spec: Dictionary = UFO_TYPES[tid] as Dictionary
		if tier >= int(spec.get("min_tier", 1)) and (spec.get("preferred_goals", []) as Array).has(goal):
			matching.append(tid)
	if not matching.is_empty():
		return matching[_rng.randi_range(0, matching.size() - 1)]
	return "scout_saucer" if tier <= 1 else "raider_corvette"


func spawn_test_ufo_in_radar() -> Dictionary:
	var hq: Dictionary = state.get_base("base_hq")
	var hq_pos: Vector2 = hq.get("pos", Vector2(0.51, 0.27)) as Vector2
	var start := Vector2(clampf(hq_pos.x - 0.12, 0.06, 0.94), clampf(hq_pos.y + 0.05, 0.14, 0.84))
	var target := Vector2(clampf(hq_pos.x + 0.04, 0.06, 0.94), clampf(hq_pos.y + 0.01, 0.14, 0.84))
	var goals: Array[String] = ["harvest", "scout", "propaganda", "raid"]
	var picked_goal: String = goals[_rng.randi_range(0, goals.size() - 1)]
	var ufo: Dictionary = spawn_ufo(picked_goal, 1, start, target)
	refresh_radar_detections()
	return ufo


func refresh_radar_detections(events: Array[Dictionary] = []) -> Array[Dictionary]:
	for ufo: Dictionary in state.ufos:
		if bool(ufo.get("detected", false)):
			continue
		var u_pos: Vector2 = ufo["pos"] as Vector2
		for base: Dictionary in state.bases:
			var r_range: float = state.get_base_radar_range(base)
			if r_range <= 0.0:
				continue
			var b_pos: Vector2 = base["pos"] as Vector2
			if u_pos.distance_to(b_pos) <= r_range:
				ufo["detected"] = true
				events.append({
					"type": "ufo_detected",
					"ufo_id": str(ufo["id"]),
					"goal": str(ufo["goal"]),
					"tier": int(ufo["tier"]),
					"continent_id": str(ufo.get("continent_id", "europe")),
					"auto_pause": true,
				})
				break
	return events


# ------------------------------------------------------------------------------
# Fighter Interception
# ------------------------------------------------------------------------------

func get_interceptor_dispatch_options(ufo_id: String) -> Array[Dictionary]:
	var ufo: Dictionary = state.get_ufo(ufo_id)
	var ufo_pos: Vector2 = ufo.get("pos", Vector2(0.5, 0.3)) as Vector2
	var options: Array[Dictionary] = []

	# Track pilots already paired greedily so two ready fighters never preview the same pilot
	var reserved_pilot_ids: Dictionary = {}
	var preassigned_pilots: Dictionary = {}
	var has_any_non_ko_pilot: bool = false
	for p: Dictionary in state.pilots:
		if not bool(p.get("knocked_out_for_run", false)):
			has_any_non_ko_pilot = true

	# Pre-collect pilots explicitly assigned to non-destroyed fighters so earlier unassigned
	# fighters never steal a pilot assigned to a later fighter in the list.
	for pf: Dictionary in state.fighters:
		if str(pf.get("status", "ready")) == "destroyed" or int(pf.get("hp", 0)) <= 0:
			continue
		var ppid: String = str(pf.get("pilot_id", ""))
		if ppid.is_empty():
			continue
		var pp: Dictionary = state.get_pilot(ppid)
		if not pp.is_empty() and not bool(pp.get("knocked_out_for_run", false)):
			preassigned_pilots[ppid] = str(pf.get("id", ""))

	for f: Dictionary in state.fighters:
		var f_id: String = str(f.get("id", ""))
		var f_status: String = str(f.get("status", "ready"))
		var hp: int = int(f.get("hp", 0))
		var max_hp: int = maxi(1, int(f.get("max_hp", 10)))
		var base_id: String = str(f.get("base_id", "base_hq"))
		var base: Dictionary = state.get_base(base_id)
		var f_pos: Vector2 = f.get("pos", base.get("pos", Vector2(0.51, 0.27))) as Vector2
		var speed: float = maxf(0.01, float(f.get("speed", 0.065)))
		var dist: float = f_pos.distance_to(ufo_pos)
		var eta_hours: float = maxf(0.1, dist / speed)

		var disp_status: String = "ready"
		var can_dispatch: bool = false
		var paired_pilot: Dictionary = {}

		if f_status == "destroyed" or hp <= 0:
			disp_status = "repairing"
		elif f_status == "repairing":
			disp_status = "repairing"
		elif f_status in ["intercepting", "engaged", "returning"]:
			disp_status = "in_flight"
			var assigned_pid: String = str(f.get("pilot_id", ""))
			if not assigned_pid.is_empty():
				paired_pilot = state.get_pilot(assigned_pid)
		elif f_status == "ready":
			var pre_pid: String = str(f.get("pilot_id", ""))
			if not pre_pid.is_empty() and not reserved_pilot_ids.has(pre_pid):
				var pre_p: Dictionary = state.get_pilot(pre_pid)
				if not pre_p.is_empty() and not bool(pre_p.get("knocked_out_for_run", false)):
					paired_pilot = pre_p
			if paired_pilot.is_empty():
				var reserved_for_fallback: Dictionary = reserved_pilot_ids.duplicate()
				for pre_k: Variant in preassigned_pilots:
					reserved_for_fallback[str(pre_k)] = true
				paired_pilot = _find_unassigned_pilot_for_base(base_id, reserved_for_fallback)
			if paired_pilot.is_empty():
				disp_status = "no_pilot" if has_any_non_ko_pilot else "pilot_ko"
			else:
				reserved_pilot_ids[str(paired_pilot["id"])] = true
				disp_status = "ready"
				can_dispatch = (not ufo.is_empty() and bool(ufo.get("detected", false)))
		else:
			disp_status = "in_flight"

		var upgrades_copy: Array[String] = []
		for raw_u: Variant in f.get("upgrades", []):
			upgrades_copy.append(str(raw_u))

		options.append({
			"fighter_id": f_id,
			"hull_id": str(f.get("hull_id", "sky_dart_mk1")),
			"fighter_name": str(f.get("name", f_id)),
			"fighter_name_key": str(f.get("name_key", "")),
			"base_id": base_id,
			"base_name": str(base.get("name", base_id)),
			"base_name_key": str(base.get("name_key", "")),
			"base_name_num": int(base.get("name_num", 2)),
			"pilot": paired_pilot.duplicate(true),
			"pilot_id": str(paired_pilot.get("id", "")),
			"hp": hp,
			"max_hp": max_hp,
			"upgrades": upgrades_copy,
			"distance": dist,
			"speed": speed,
			"eta_hours": eta_hours,
			"status": disp_status,
			"can_dispatch": can_dispatch,
		})

	options.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_ready: bool = bool(a.get("can_dispatch", false))
		var b_ready: bool = bool(b.get("can_dispatch", false))
		if a_ready != b_ready:
			return a_ready
		return float(a.get("eta_hours", 999.0)) < float(b.get("eta_hours", 999.0))
	)
	return options


func dispatch_interceptors(ufo_id: String, fighter_ids: Array[String]) -> Dictionary:
	var ufo: Dictionary = state.get_ufo(ufo_id)
	if ufo.is_empty():
		return {"ok": false, "launched": [], "rejected": fighter_ids.duplicate(), "ufo_id": ufo_id, "reason_key": "geoscape.error.invalid_dispatch"}
	if not bool(ufo.get("detected", false)):
		return {"ok": false, "launched": [], "rejected": fighter_ids.duplicate(), "ufo_id": ufo_id, "reason_key": "geoscape.error.ufo_undetected"}

	var launched: Array[Dictionary] = []
	var rejected: Array[Dictionary] = []
	var used_fighters: Dictionary = {}

	for fid: String in fighter_ids:
		if used_fighters.has(fid):
			continue
		used_fighters[fid] = true
		var fighter: Dictionary = state.get_fighter(fid)
		if fighter.is_empty():
			rejected.append({"fighter_id": fid, "reason_key": "geoscape.error.invalid_dispatch"})
			continue
		if str(fighter.get("status", "ready")) != "ready" or int(fighter.get("hp", 0)) <= 0:
			rejected.append({"fighter_id": fid, "reason_key": "geoscape.error.fighter_busy"})
			continue
		var pilot: Dictionary = {}
		var pre_pid: String = str(fighter.get("pilot_id", ""))
		if not pre_pid.is_empty():
			var pre_p: Dictionary = state.get_pilot(pre_pid)
			if not pre_p.is_empty() and not bool(pre_p.get("knocked_out_for_run", false)):
				pilot = pre_p
		if pilot.is_empty():
			pilot = _find_unassigned_pilot_for_base(str(fighter.get("base_id", "base_hq")), {})
		if pilot.is_empty():
			rejected.append({"fighter_id": fid, "reason_key": "geoscape.error.pilot_ko"})
			continue
		var res: Dictionary = dispatch_fighter(fid, str(pilot["id"]), ufo_id)
		if bool(res.get("ok", false)):
			launched.append(res)
		else:
			rejected.append({"fighter_id": fid, "reason_key": str(res.get("reason_key", "geoscape.error.invalid_dispatch"))})

	return {
		"ok": not launched.is_empty(),
		"launched": launched,
		"rejected": rejected,
		"ufo_id": ufo_id,
	}


func _find_unassigned_pilot_for_base(base_id: String, excluded_ids: Dictionary) -> Dictionary:
	# Prefer available pilot stationed at the same base first
	for p: Dictionary in state.pilots:
		var pid: String = str(p.get("id", ""))
		if excluded_ids.has(pid):
			continue
		if bool(p.get("knocked_out_for_run", false)):
			continue
		if not str(p.get("assigned_fighter_id", "")).is_empty():
			continue
		if str(p.get("base_id", "")) == base_id:
			return p
	# Global fallback for unassigned ready pilots
	for p: Dictionary in state.pilots:
		var pid: String = str(p.get("id", ""))
		if excluded_ids.has(pid):
			continue
		if bool(p.get("knocked_out_for_run", false)):
			continue
		if not str(p.get("assigned_fighter_id", "")).is_empty():
			continue
		return p
	return {}


func dispatch_fighter(fighter_id: String, pilot_id: String, ufo_id: String) -> Dictionary:
	var fighter: Dictionary = state.get_fighter(fighter_id)
	var pilot: Dictionary = state.get_pilot(pilot_id)
	var ufo: Dictionary = state.get_ufo(ufo_id)

	if fighter.is_empty() or pilot.is_empty() or ufo.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.invalid_dispatch"}
	if str(fighter.get("status", "ready")) != "ready" or int(fighter.get("hp", 0)) <= 0:
		return {"ok": false, "reason_key": "geoscape.error.fighter_busy"}
	if bool(pilot.get("knocked_out_for_run", false)):
		return {"ok": false, "reason_key": "geoscape.error.pilot_ko"}
	if not bool(ufo.get("detected", false)):
		return {"ok": false, "reason_key": "geoscape.error.ufo_undetected"}

	# Keep bidirectional pilot<->fighter assignment clean
	var prev_f_id: String = str(pilot.get("assigned_fighter_id", ""))
	if not prev_f_id.is_empty() and prev_f_id != fighter_id:
		var prev_f: Dictionary = state.get_fighter(prev_f_id)
		if not prev_f.is_empty():
			var prev_st: String = str(prev_f.get("status", "ready"))
			if prev_st in ["intercepting", "engaged", "returning"]:
				return {"ok": false, "reason_key": "base.error.pilot_in_flight"}
			if str(prev_f.get("pilot_id", "")) == pilot_id:
				prev_f["pilot_id"] = ""

	var old_pid: String = str(fighter.get("pilot_id", ""))
	if not old_pid.is_empty() and old_pid != pilot_id:
		var old_p: Dictionary = state.get_pilot(old_pid)
		if not old_p.is_empty() and str(old_p.get("assigned_fighter_id", "")) == fighter_id:
			old_p["assigned_fighter_id"] = ""

	fighter["status"] = "intercepting"
	fighter["pilot_id"] = pilot_id
	fighter["target_ufo_id"] = ufo_id
	fighter["target_pos"] = ufo["pos"] as Vector2
	pilot["assigned_fighter_id"] = fighter_id
	if _data != null:
		RosterManager.new(_data).refill_pilot_ordnance(state, pilot)
	return {"ok": true, "fighter_id": fighter_id, "pilot_id": pilot_id, "ufo_id": ufo_id}


func get_wingman_count(fighter_id: String, ufo_id: String) -> int:
	var count: int = 0
	for f: Dictionary in state.fighters:
		if str(f.get("id", "")) == fighter_id:
			continue
		if str(f.get("target_ufo_id", "")) == ufo_id and str(f.get("status", "")) in ["intercepting", "engaged"] and int(f.get("hp", 0)) > 0:
			count += 1
	return count


func resolve_fighter_interception(fighter_id: String, ufo_id: String, skill_id: String) -> Dictionary:
	var fighter: Dictionary = state.get_fighter(fighter_id)
	var ufo: Dictionary = state.get_ufo(ufo_id)
	if fighter.is_empty() or ufo.is_empty():
		return {"executed": false, "reason": "missing_target"}

	var pilot_id: String = str(fighter.get("pilot_id", ""))
	var pilot: Dictionary = state.get_pilot(pilot_id)
	if pilot.is_empty():
		return {"executed": false, "reason": "missing_pilot"}

	var wingmen: int = get_wingman_count(fighter_id, ufo_id)
	var result: Dictionary = interception_resolver.resolve_interception(
		pilot,
		fighter,
		ufo,
		skill_id,
		state.difficulty_tier,
		state.active_global_effects,
		wingmen
	)
	if not bool(result.get("executed", false)):
		return result

	state.sync_unit_to_persistent(pilot, true)

	if bool(result.get("ufo_removed", false)):
		_ufos_downed_this_cycle += 1
		var u_pos: Vector2 = ufo["pos"] as Vector2
		var u_tier: int = int(ufo.get("max_challenge_tier", ufo.get("tier", 1)))
		var u_grid: int = clampi(int(ufo.get("grid_size", 5)), 5, 8)
		var u_cont: String = str(ufo.get("continent_id", "europe"))
		_remove_ufo(ufo_id)

		if bool(result.get("spawn_crashed_ufo", false)):
			var site: Dictionary = _spawn_mission_site("crashed_ufo", maxi(1, u_tier), u_pos, u_cont, 48.0, _scale_ac_penalty(int(_bal("alien_control.goal_penalties.ignored_landed_ufo", 3))), u_grid)
			result["spawned_site_id"] = str(site["id"])
			state.run_stats["ufos_crashed"] = int(state.run_stats.get("ufos_crashed", 0)) + 1
		else:
			state.run_stats["ufos_destroyed"] = int(state.run_stats.get("ufos_destroyed", 0)) + 1

	# Award salvage credits, resources, and Alien War Exhaustion
	state.credits += int(result.get("credits_gained", 0))
	var res_gained: Dictionary = result.get("resources_gained", {}) as Dictionary
	for rk: Variant in res_gained:
		var r_id: String = str(rk)
		state.resources[r_id] = int(state.resources.get(r_id, 0)) + int(res_gained[rk])

	var exh_gain: int = int(result.get("exhaustion_gained", 0))
	if exh_gain > 0:
		_add_exhaustion(exh_gain)

	# Return fighters cleanly: on win return ALL interceptors chasing/engaged on this UFO;
	# on failure keep surviving fighter engaged so the player can repeat the attack or return individually.
	var craft_destroyed: bool = bool(result.get("craft_destroyed", false))
	var ufo_removed: bool = bool(result.get("ufo_removed", false))
	if craft_destroyed:
		fighter["target_ufo_id"] = ""
		fighter["pilot_id"] = ""
		pilot["assigned_fighter_id"] = ""
	if ufo_removed:
		for f: Dictionary in state.fighters:
			if str(f.get("target_ufo_id", "")) == ufo_id and str(f.get("status", "")) != "destroyed":
				return_fighter_to_base(str(f["id"]))
	elif not craft_destroyed:
		fighter["status"] = "engaged"
		ufo["engaged"] = true
	else:
		_refresh_ufo_engaged_flag(ufo_id)

	result["pilot_name"] = str(pilot.get("name", pilot_id))
	result["pilot_gender"] = str(pilot.get("gender", "m"))
	return result


func get_engaged_fighters_for_ufo(ufo_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f: Dictionary in state.fighters:
		if str(f.get("target_ufo_id", "")) == ufo_id and str(f.get("status", "")) == "engaged" and int(f.get("hp", 0)) > 0:
			out.append(f)
	return out


func return_fighter_to_base(fighter_id: String) -> void:
	var fighter: Dictionary = state.get_fighter(fighter_id)
	if fighter.is_empty():
		return
	var ufo_id: String = str(fighter.get("target_ufo_id", ""))
	var home: Dictionary = state.get_base(str(fighter.get("base_id", "base_hq")))
	if str(fighter.get("status", "")) != "destroyed":
		fighter["status"] = "returning"
		fighter["target_ufo_id"] = ""
		fighter["target_pos"] = home.get("pos", Vector2(0.51, 0.27)) as Vector2
	if not ufo_id.is_empty():
		_refresh_ufo_engaged_flag(ufo_id)


func break_off_interception(fighter_id: String) -> void:
	return_fighter_to_base(fighter_id)


func _refresh_ufo_engaged_flag(ufo_id: String) -> void:
	var ufo: Dictionary = state.get_ufo(ufo_id)
	if ufo.is_empty():
		return
	ufo["engaged"] = not get_engaged_fighters_for_ufo(ufo_id).is_empty()


# ------------------------------------------------------------------------------
# Transport Dispatch & Mission Return
# ------------------------------------------------------------------------------

func dispatch_transport(transport_id: String, site_id: String, squad_ids: Array) -> Dictionary:
	var transport: Dictionary = state.get_transport(transport_id)
	var site: Dictionary = state.get_mission_site(site_id)
	if transport.is_empty() or site.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.invalid_dispatch"}
	if str(transport.get("status", "ready")) != "ready":
		return {"ok": false, "reason_key": "geoscape.error.transport_busy"}
	if squad_ids.is_empty() or squad_ids.size() > 3:
		return {"ok": false, "reason_key": "geoscape.error.invalid_squad_size"}

	var valid_ids: Array[String] = []
	for raw_sid: Variant in squad_ids:
		var sid: String = str(raw_sid)
		var soldier: Dictionary = state.get_soldier(sid)
		if soldier.is_empty():
			continue
		if bool(soldier.get("knocked_out_for_run", false)) or int(soldier.get("hp", 0)) <= 0:
			return {"ok": false, "reason_key": "geoscape.error.soldier_ko"}
		valid_ids.append(sid)

	if valid_ids.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.invalid_squad_size"}

	transport["status"] = "in_flight"
	transport["target_site_id"] = site_id
	transport["target_pos"] = site["pos"] as Vector2
	transport["squad_ids"] = valid_ids
	return {"ok": true, "transport_id": transport_id, "site_id": site_id, "squad_ids": valid_ids}


func apply_mission_summary(summary: Dictionary, mission_site_id: String) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var outcome: int = int(summary.get("outcome", MissionSummary.Outcome.RETREAT))

	# 1. Economy & loot
	var earned_credits: int = int(summary.get("total_credits_earned", 0))
	state.credits += earned_credits

	var res_earned: Dictionary = summary.get("resources_earned", {}) as Dictionary
	for rk: Variant in res_earned:
		var r_id: String = str(rk)
		state.resources[r_id] = int(state.resources.get(r_id, 0)) + int(res_earned[rk])

	for raw_disc: Variant in summary.get("alien_tech_discoveries", []):
		var disc: Dictionary = raw_disc as Dictionary
		if not bool(disc.get("is_duplicate", false)):
			var tid: String = str(disc.get("item_id", ""))
			if not tid.is_empty() and not state.obtained_alien_tech_ids.has(tid):
				state.obtained_alien_tech_ids.append(tid)

	# 2. Soldier HP, KO & persistent XP sync
	for raw_st: Variant in summary.get("soldier_stats", []):
		var st: Dictionary = raw_st as Dictionary
		var sid: String = str(st.get("id", ""))
		var soldier: Dictionary = state.get_soldier(sid)
		if soldier.is_empty():
			continue
		soldier["xp"] = int(soldier.get("xp", 0)) + int(st.get("xp_earned", 0))
		var new_hp: int = clampi(int(st.get("hp", soldier.get("hp", 10))), 0, int(soldier.get("max_hp", 10)))
		soldier["hp"] = new_hp
		if new_hp <= 0:
			soldier["knocked_out_for_run"] = true
		if st.has("remaining_charges") and typeof(st["remaining_charges"]) == TYPE_DICTIONARY:
			soldier["mission_charges"] = (st["remaining_charges"] as Dictionary).duplicate(true)
		state.sync_unit_to_persistent(soldier, false)

	# 3. Mission site removal & ET unopposed penalty on Retreat / Squad KO
	var site: Dictionary = state.get_mission_site(mission_site_id)
	var site_penalty: int = int(site.get("expire_penalty", 5)) if not site.is_empty() else 5
	var site_type: String = str(site.get("mission_type", "landed_ufo")) if not site.is_empty() else "landed_ufo"
	_remove_mission_site(mission_site_id)

	# Return any transport assigned to this site back to ready at its home base
	for transport: Dictionary in state.transports:
		if str(transport.get("target_site_id", "")) == mission_site_id:
			var home: Dictionary = state.get_base(str(transport.get("base_id", "base_hq")))
			transport["status"] = "ready"
			transport["target_site_id"] = ""
			transport["squad_ids"] = []
			transport["pos"] = home.get("pos", Vector2(0.51, 0.27)) as Vector2
			transport["target_pos"] = home.get("pos", Vector2(0.51, 0.27)) as Vector2

	# 4. Victory-path & Alien Control deltas (centralized balance.json + anti-snowball caps)
	var is_outpost: bool = (site_type == "alien_outpost")
	var ac_delta: int = 0
	if outcome == MissionSummary.Outcome.VICTORY:
		if summary.has("alien_control_delta") and int(summary.get("alien_control_delta", 0)) < 0:
			ac_delta = int(summary["alien_control_delta"])
		else:
			ac_delta = int(_bal("alien_control.mission_win_relief." + site_type, -3))
	else:
		var retreat_pen: int = _scale_ac_penalty(int(_bal("alien_control.goal_penalties.mission_retreat_or_ko_penalty", 3)))
		ac_delta = int(summary.get("alien_control_delta", 0)) + site_penalty + retreat_pen
	state.alien_control = clampi(state.alien_control + ac_delta, 0, int(_bal("alien_control.max", 100)))
	_record_peak_alien_control()

	# Update campaign telemetry
	if outcome == MissionSummary.Outcome.VICTORY:
		state.run_stats["missions_won"] = int(state.run_stats.get("missions_won", 0)) + 1
	elif outcome == MissionSummary.Outcome.RETREAT:
		state.run_stats["missions_retreated"] = int(state.run_stats.get("missions_retreated", 0)) + 1
	elif outcome == MissionSummary.Outcome.SQUAD_KO:
		state.run_stats["missions_ko"] = int(state.run_stats.get("missions_ko", 0)) + 1
	state.run_stats["alien_techs_collected"] = state.obtained_alien_tech_ids.size()

	var exh_cap: int = int(_bal("victory_meters.mission_exhaustion_cap_outpost", 45)) if is_outpost else int(_bal("victory_meters.mission_exhaustion_cap_standard", 22))
	var exh_delta: int = mini(maxi(0, int(summary.get("alien_exhaustion_delta", 0))), exh_cap)
	if exh_delta > 0:
		if state.active_global_effects.has("exhaustion_gains_plus_25_pct"):
			exh_delta = roundi(float(exh_delta) * 1.25)
		var revealed_now: bool = _add_exhaustion(exh_delta)
		if revealed_now:
			events.append({"type": "exhaustion_revealed", "auto_pause": true})

	var trust_cap: int = int(_bal("victory_meters.mission_trust_cap_outpost", 35)) if is_outpost else int(_bal("victory_meters.mission_trust_cap_standard", 22))
	var trust_delta: int = mini(maxi(0, int(summary.get("diplomatic_trust_delta", 0))), trust_cap)
	if trust_delta > 0:
		if state.active_global_effects.has("diplomatic_trust_gains_plus_25_pct"):
			trust_delta = roundi(float(trust_delta) * 1.25)
		var t_tgt: int = state.get_diplomatic_trust_target(_data)
		state.diplomatic_trust = clampi(state.diplomatic_trust + trust_delta, 0, t_tgt)

	base_ops.check_special_mission_unlocks(state, events)

	events.append({
		"type": "mission_debrief_applied",
		"mission_type": site_type,
		"outcome": outcome,
		"credits": earned_credits,
		"alien_control_delta": ac_delta,
	})

	if outcome == MissionSummary.Outcome.VICTORY and state.run_status == "active":
		if site_type == "mothership_finale":
			state.run_status = "victory_military"
			events.append(_make_run_ended_event(true, "military", "mothership_finale"))
		elif site_type == "peace_summit":
			state.run_status = "victory_diplomatic"
			events.append(_make_run_ended_event(true, "diplomacy", "peace_summit"))

	_check_end_conditions(events)
	return events


# ------------------------------------------------------------------------------
# Funding Cycle & Crisis Forecast (GDD Sections 7 & 8)
# ------------------------------------------------------------------------------

func calculate_projected_funding_breakdown() -> Dictionary:
	var raw_income: int = int(_bal("economy.base_continental_payout", 580))
	var d_cfg: Dictionary = _diff_cfg()
	var fund_mult: float = float(d_cfg.get("funding_multiplier", 1.0))

	var control_factor: float = clampf(1.0 - (float(state.alien_control) / 120.0), 0.10, 1.0)
	var scaled_income: int = roundi(float(raw_income) * fund_mult * control_factor)

	var base_upkeep: int = state.bases.size() * int(_bal("economy.base_upkeep", 70))
	var fighter_upkeep: int = state.get_operational_fighters().size() * int(_bal("economy.fighter_upkeep", 35))
	var staff_upkeep: int = (state.scientists + state.technicians) * int(_bal("economy.staff_upkeep", 10))
	var extra_fac_count: int = 0
	for b: Dictionary in state.bases:
		for raw_f: Variant in b.get("facilities", []):
			var fid: String = str(raw_f)
			if fid != "soldier_quarters" and fid != "storage":
				extra_fac_count += 1
	var facility_upkeep: int = extra_fac_count * int(_bal("economy.facility_upkeep", 15))
	var soldier_upkeep: int = maxi(0, state.get_active_soldiers().size() - 3) * int(_bal("economy.soldier_upkeep", 10))
	var total_upkeep: int = base_upkeep + fighter_upkeep + staff_upkeep + facility_upkeep + soldier_upkeep + state.extra_upkeep

	return {
		"gross_income": scaled_income,
		"upkeep": total_upkeep,
		"base_upkeep": base_upkeep,
		"fighter_upkeep": fighter_upkeep,
		"staff_upkeep": staff_upkeep,
		"facility_upkeep": facility_upkeep,
		"soldier_upkeep": soldier_upkeep,
		"net": scaled_income - total_upkeep,
	}


func calculate_projected_funding_net() -> int:
	return int(calculate_projected_funding_breakdown()["net"])


func evaluate_crisis_forecast() -> Dictionary:
	var reasons: Array[String] = []
	var ac: int = state.alien_control
	var net: int = calculate_projected_funding_net()
	var active_soldiers: int = state.get_active_soldiers().size()
	var active_fighters: int = state.get_operational_fighters().size()

	# Check Red Emergency ("Critical Point") conditions first
	var is_red: bool = false
	if ac >= 85 and active_fighters == 0:
		is_red = true
		reasons.append("geoscape.crisis.red_control_no_fighters")
	if state.credits + net < 0 and net < 0:
		is_red = true
		reasons.append("geoscape.crisis.red_bankruptcy")
	if active_soldiers == 0 and state.credits < RunState.RECRUIT_SOLDIER_COST:
		is_red = true
		reasons.append("geoscape.crisis.red_no_soldiers")

	if is_red:
		return {
			"level": "red",
			"reasons": reasons,
			"show_veteran_restart": true,
		}

	# Check Yellow Warning conditions
	var is_yellow: bool = false
	if ac >= 70:
		is_yellow = true
		reasons.append("geoscape.crisis.yellow_control")
	if net < 0:
		is_yellow = true
		reasons.append("geoscape.crisis.yellow_negative_income")
	if active_soldiers <= 2:
		is_yellow = true
		reasons.append("geoscape.crisis.yellow_low_squad")

	if is_yellow:
		return {
			"level": "yellow",
			"reasons": reasons,
			"show_veteran_restart": false,
		}

	return {
		"level": "none",
		"reasons": reasons,
		"show_veteran_restart": false,
	}


# ------------------------------------------------------------------------------
# Internal Sub-Step Tickers
# ------------------------------------------------------------------------------

func _tick_ufo_spawning(step: float, _events: Array[Dictionary]) -> void:
	if not auto_spawning_enabled:
		return
	state.next_ufo_spawn_hours -= step
	if state.next_ufo_spawn_hours <= 0.0:
		var tier: int = 1
		if state.game_hours >= 120.0:
			tier = 2
		if state.game_hours >= 240.0:
			tier = 3
		var goal: String = UFO_GOALS[_rng.randi_range(0, UFO_GOALS.size() - 1)]
		spawn_ufo(goal, tier)
		state.next_ufo_spawn_hours = _roll_next_ufo_delay()


func _tick_ufos(step: float, events: Array[Dictionary]) -> void:
	var finished_ids: Array[String] = []
	for ufo: Dictionary in state.ufos:
		if bool(ufo.get("engaged", false)):
			continue
		var pos: Vector2 = ufo["pos"] as Vector2
		var target: Vector2 = ufo["target_pos"] as Vector2
		var speed: float = float(ufo.get("speed", 0.028))
		var dist: float = pos.distance_to(target)
		var move_dist: float = speed * step
		if dist <= move_dist + 0.005:
			ufo["pos"] = target
			finished_ids.append(str(ufo["id"]))
			_execute_ufo_goal(ufo, events)
		else:
			ufo["pos"] = pos + (target - pos).normalized() * move_dist

	for uid: String in finished_ids:
		_remove_ufo(uid)


func _execute_ufo_goal(ufo: Dictionary, events: Array[Dictionary]) -> void:
	var goal: String = str(ufo.get("goal", "scout"))
	var tier: int = int(ufo.get("max_challenge_tier", ufo.get("tier", 1)))
	var grid_sz: int = clampi(int(ufo.get("grid_size", 5)), 5, 8)
	var pos: Vector2 = ufo["pos"] as Vector2
	var cont: String = str(ufo.get("continent_id", "europe"))

	match goal:
		"scout":
			var d_sc: int = _scale_ac_penalty(int(_bal("alien_control.goal_penalties.scout", 2)))
			state.alien_control = clampi(state.alien_control + d_sc, 0, int(_bal("alien_control.max", 100)))
			_record_peak_alien_control()
			events.append({"type": "ufo_goal_scout", "delta": d_sc, "continent_id": cont})
		"propaganda":
			var d_pr: int = _scale_ac_penalty(int(_bal("alien_control.goal_penalties.propaganda", 4)))
			state.alien_control = clampi(state.alien_control + d_pr, 0, int(_bal("alien_control.max", 100)))
			_record_peak_alien_control()
			events.append({"type": "ufo_goal_propaganda", "delta": d_pr, "continent_id": cont})
		"harvest":
			var d_lu: int = _scale_ac_penalty(int(_bal("alien_control.goal_penalties.ignored_landed_ufo", 3)))
			var site: Dictionary = _spawn_mission_site("landed_ufo", tier, pos, cont, 36.0, d_lu, grid_sz)
			events.append({"type": "site_spawned", "site_id": str(site["id"]), "mission_type": "landed_ufo", "continent_id": cont, "auto_pause": bool(ufo.get("detected", false))})
		"construct_outpost":
			var out_grid: int = int(_bal("special_mission_grids.alien_outpost", 7))
			var d_ao: int = _scale_ac_penalty(int(_bal("alien_control.goal_penalties.active_alien_outpost_per_cycle", 4)))
			var site: Dictionary = _spawn_mission_site("alien_outpost", maxi(2, tier), pos, cont, 72.0, d_ao, out_grid)
			events.append({"type": "site_spawned", "site_id": str(site["id"]), "mission_type": "alien_outpost", "continent_id": cont, "auto_pause": true})
		"raid":
			var d_cc: int = _scale_ac_penalty(int(_bal("alien_control.goal_penalties.ignored_city_crisis", 7)))
			var site: Dictionary = _spawn_mission_site("city_crisis", maxi(1, tier), pos, cont, 24.0, d_cc, grid_sz)
			events.append({"type": "site_spawned", "site_id": str(site["id"]), "mission_type": "city_crisis", "continent_id": cont, "auto_pause": true})


func _tick_fighters(step: float, events: Array[Dictionary]) -> void:
	for fighter: Dictionary in state.fighters:
		var st: String = str(fighter.get("status", "ready"))
		if st == "intercepting":
			var ufo_id: String = str(fighter.get("target_ufo_id", ""))
			var ufo: Dictionary = state.get_ufo(ufo_id)
			if ufo.is_empty():
				var home: Dictionary = state.get_base(str(fighter.get("base_id", "base_hq")))
				fighter["status"] = "returning"
				fighter["target_ufo_id"] = ""
				fighter["target_pos"] = home.get("pos", Vector2(0.51, 0.27)) as Vector2
				continue
			var target_pos: Vector2 = ufo["pos"] as Vector2
			fighter["target_pos"] = target_pos
			var pos: Vector2 = fighter["pos"] as Vector2
			var move_dist: float = float(fighter.get("speed", 0.065)) * step
			var dist: float = pos.distance_to(target_pos)
			if dist <= move_dist + CONTACT_DIST:
				fighter["pos"] = target_pos
				fighter["status"] = "engaged"
				ufo["engaged"] = true
				events.append({
					"type": "interception_ready",
					"fighter_id": str(fighter["id"]),
					"pilot_id": str(fighter.get("pilot_id", "")),
					"ufo_id": ufo_id,
					"auto_pause": true,
				})
			else:
				fighter["pos"] = pos + (target_pos - pos).normalized() * move_dist
		elif st == "returning":
			var home: Dictionary = state.get_base(str(fighter.get("base_id", "base_hq")))
			var home_pos: Vector2 = home.get("pos", Vector2(0.51, 0.27)) as Vector2
			var pos: Vector2 = fighter["pos"] as Vector2
			var move_dist: float = float(fighter.get("speed", 0.065)) * step
			if pos.distance_to(home_pos) <= move_dist + 0.008:
				fighter["pos"] = home_pos
				fighter["status"] = "ready"
				var pid: String = str(fighter.get("pilot_id", ""))
				if not pid.is_empty():
					var p: Dictionary = state.get_pilot(pid)
					if p.is_empty() or bool(p.get("knocked_out_for_run", false)):
						if not p.is_empty() and str(p.get("assigned_fighter_id", "")) == str(fighter.get("id", "")):
							p["assigned_fighter_id"] = ""
						fighter["pilot_id"] = ""
					else:
						p["assigned_fighter_id"] = str(fighter.get("id", ""))
			else:
				fighter["pos"] = pos + (home_pos - pos).normalized() * move_dist


func _tick_transports(step: float, events: Array[Dictionary]) -> void:
	for transport: Dictionary in state.transports:
		if str(transport.get("status", "ready")) != "in_flight":
			continue
		var site_id: String = str(transport.get("target_site_id", ""))
		var site: Dictionary = state.get_mission_site(site_id)
		if site.is_empty():
			var home: Dictionary = state.get_base(str(transport.get("base_id", "base_hq")))
			transport["status"] = "ready"
			transport["target_site_id"] = ""
			transport["squad_ids"] = []
			transport["pos"] = home.get("pos", Vector2(0.51, 0.27)) as Vector2
			continue

		var target_pos: Vector2 = site["pos"] as Vector2
		var pos: Vector2 = transport["pos"] as Vector2
		var speed_mult: float = 1.35 if state.active_global_effects.has("transport_speed_plus_35_pct") else 1.0
		var move_dist: float = float(transport.get("speed", 0.055)) * speed_mult * step
		if pos.distance_to(target_pos) <= move_dist + CONTACT_DIST:
			transport["pos"] = target_pos
			transport["status"] = "arrived"
			events.append({
				"type": "mission_ready",
				"transport_id": str(transport["id"]),
				"site_id": site_id,
				"squad_ids": (transport.get("squad_ids", []) as Array).duplicate(),
				"auto_pause": true,
			})
		else:
			transport["pos"] = pos + (target_pos - pos).normalized() * move_dist


func _tick_transfers(step: float, events: Array[Dictionary]) -> void:
	if state.transfers.is_empty():
		return
	var done_indices: Array[int] = []
	for i: int in range(state.transfers.size()):
		var xf: Dictionary = state.transfers[i]
		xf["hours_remaining"] = float(xf.get("hours_remaining", 0.0)) - step
		if float(xf["hours_remaining"]) <= 0.0001:
			var kind: String = str(xf.get("entity_kind", ""))
			var eid: String = str(xf.get("entity_id", ""))
			var from_b: String = str(xf.get("from_base_id", ""))
			var to_b: String = str(xf.get("to_base_id", ""))
			var dest_base: Dictionary = state.get_base(to_b)
			var dest_pos: Vector2 = dest_base.get("pos", Vector2(0.51, 0.27)) as Vector2
			match kind:
				"soldier":
					var s: Dictionary = state.get_soldier(eid)
					if not s.is_empty():
						s["base_id"] = to_b
						s["in_transit"] = false
				"pilot":
					var p: Dictionary = state.get_pilot(eid)
					if not p.is_empty():
						p["base_id"] = to_b
						p["in_transit"] = false
				"fighter":
					var f: Dictionary = state.get_fighter(eid)
					if not f.is_empty():
						f["base_id"] = to_b
						f["pos"] = dest_pos
						f["target_pos"] = dest_pos
						if str(f.get("status", "")) == "transferring":
							f["status"] = "ready"
				"transport":
					var tr: Dictionary = state.get_transport(eid)
					if not tr.is_empty():
						tr["base_id"] = to_b
						tr["pos"] = dest_pos
						tr["target_pos"] = dest_pos
						if str(tr.get("status", "")) == "transferring":
							tr["status"] = "ready"
			events.append({
				"type": "transfer_completed",
				"entity_kind": kind,
				"entity_id": eid,
				"from_base_id": from_b,
				"to_base_id": to_b,
			})
			done_indices.append(i)
	for j: int in range(done_indices.size() - 1, -1, -1):
		state.transfers.remove_at(done_indices[j])


func _tick_mission_sites(step: float, events: Array[Dictionary]) -> void:
	var expired_ids: Array[String] = []
	for site: Dictionary in state.mission_sites:
		var site_id: String = str(site["id"])
		var has_arrived_transport: bool = false
		for transport: Dictionary in state.transports:
			if str(transport.get("status", "")) == "arrived" and str(transport.get("target_site_id", "")) == site_id:
				has_arrived_transport = true
				break
		if has_arrived_transport:
			continue

		var rem: float = float(site.get("hours_remaining", 36.0)) - step
		site["hours_remaining"] = rem
		if rem <= 0.0:
			expired_ids.append(site_id)
			var pen: int = int(site.get("expire_penalty", 4))
			state.alien_control = clampi(state.alien_control + pen, 0, 100)
			_record_peak_alien_control()
			events.append({
				"type": "site_expired",
				"site_id": site_id,
				"mission_type": str(site.get("mission_type", "landed_ufo")),
				"delta": pen,
			})
	for sid: String in expired_ids:
		_remove_mission_site(sid)


func _tick_facilities(step: float, events: Array[Dictionary]) -> void:
	for base: Dictionary in state.bases:
		var queue: Array = base.get("facility_queue", []) as Array
		if queue.is_empty():
			continue
		var finished_indices: Array[int] = []
		for i: int in range(queue.size()):
			var entry: Dictionary = queue[i] as Dictionary
			entry["hours_remaining"] = float(entry.get("hours_remaining", 0.0)) - step
			if float(entry["hours_remaining"]) <= 0.0001:
				var fid: String = str(entry.get("facility_id", ""))
				var facs: Array = base.get("facilities", []) as Array
				if not facs.has(fid):
					facs.append(fid)
				finished_indices.append(i)
				events.append({
					"type": "facility_completed",
					"base_id": str(base["id"]),
					"facility_id": fid,
				})
		for j: int in range(finished_indices.size() - 1, -1, -1):
			queue.remove_at(finished_indices[j])


func _tick_hourly_recovery(step: float, events: Array[Dictionary] = []) -> void:
	_recovery_hour_accum += step
	if _recovery_hour_accum < 1.0:
		return
	var whole_hours: int = int(floor(_recovery_hour_accum))
	_recovery_hour_accum -= float(whole_hours)

	for _h: int in range(whole_hours):
		var res_evs: Array[Dictionary] = base_ops.tick_research_hour(state, _rng)
		for rev: Dictionary in res_evs:
			if str(rev.get("type", "")) == "research_completed":
				state.run_stats["techs_researched"] = int(state.run_stats.get("techs_researched", 0)) + 1
			events.append(rev)

	for s: Dictionary in state.soldiers:
		if bool(s.get("knocked_out_for_run", false)):
			continue
		var base: Dictionary = state.get_base(str(s.get("base_id", "base_hq")))
		var facs: Array = base.get("facilities", []) as Array if not base.is_empty() else []
		var assignment: String = str(s.get("assignment", "duty"))

		var hp: int = int(s.get("hp", 0))
		var max_hp: int = int(s.get("max_hp", 10))
		if hp > 0 and hp < max_hp:
			var has_adv: bool = facs.has("advanced_medbay")
			var has_med: bool = facs.has("medbay")
			var rate: float = 0.25
			if has_adv:
				rate = 2.0 if assignment == "medbay" else 1.5
			elif has_med:
				rate = 1.5 if assignment == "medbay" else 1.0
			if (has_adv or has_med) and state.active_global_effects.has("medbay_heal_rate_plus_25_pct"):
				rate *= 1.25
			var accum: float = float(s.get("heal_accum", 0.0)) + (rate * float(whole_hours))
			var gain: int = int(floor(accum))
			if gain > 0:
				var healed_hp: int = mini(max_hp, hp + gain)
				s["hp"] = healed_hp
				accum -= float(gain)
				if healed_hp >= max_hp and assignment == "medbay":
					var prev_assign: String = str(s.get("pre_medbay_assignment", "duty"))
					if prev_assign == "training_gym" and not facs.has("training_gym"):
						prev_assign = "duty"
					if prev_assign != "training_gym":
						prev_assign = "duty"
					s["assignment"] = prev_assign
					s.erase("pre_medbay_assignment")
					assignment = prev_assign
					events.append({
						"type": "soldier_healed",
						"soldier_id": str(s.get("id", "")),
						"soldier_name": str(s.get("name", "")),
						"gender": str(s.get("gender", "m")),
						"assignment": prev_assign,
					})
			s["heal_accum"] = accum

		if assignment == "training_gym" and facs.has("training_gym"):
			s["xp"] = int(s.get("xp", 0)) + (4 * whole_hours)
			state.sync_unit_to_persistent(s, false)

	for p: Dictionary in state.pilots:
		if bool(p.get("knocked_out_for_run", false)):
			continue
		var base: Dictionary = state.get_base(str(p.get("base_id", "base_hq")))
		var facs: Array = base.get("facilities", []) as Array if not base.is_empty() else []
		if str(p.get("assignment", "duty")) == "training_gym" and facs.has("training_gym"):
			p["xp"] = int(p.get("xp", 0)) + (4 * whole_hours)
			state.sync_unit_to_persistent(p, true)

	for f: Dictionary in state.fighters:
		if str(f.get("status", "ready")) != "ready":
			continue
		var hp: int = int(f.get("hp", 0))
		var max_hp: int = int(f.get("max_hp", 10))
		if hp <= 0 or hp >= max_hp:
			continue
		var repair_rate: float = 0.5 * (1.30 if state.active_global_effects.has("fighter_repair_rate_plus_30_pct") else 1.0)
		var accum: float = float(f.get("repair_accum", 0.0)) + (repair_rate * float(whole_hours))
		var gain: int = int(floor(accum))
		if gain > 0:
			f["hp"] = mini(max_hp, hp + gain)
			accum -= float(gain)
		f["repair_accum"] = accum


func _execute_funding_cycle(events: Array[Dictionary]) -> void:
	var breakdown: Dictionary = calculate_projected_funding_breakdown()
	var net: int = int(breakdown["net"])
	state.credits += net
	# Active alien outposts apply per-cycle pressure
	for s: Dictionary in state.mission_sites:
		if str(s.get("mission_type", "")) == "alien_outpost":
			var pen: int = _scale_ac_penalty(int(_bal("alien_control.goal_penalties.active_alien_outpost_per_cycle", 6)))
			state.alien_control = clampi(state.alien_control + pen, 0, int(_bal("alien_control.max", 100)))
			_record_peak_alien_control()
	# Escalating passive invasion pressure once higher UFO tiers unlock (Tier 1 Scouts = 0)
	var passive_per_tier: int = int(_bal("alien_control.goal_penalties.passive_cycle_pressure_per_tier", 2))
	if passive_per_tier > 0 and _data != null and _data.has_method("get_all_ufo_classes"):
		var day: float = state.game_hours / 24.0
		var won: int = int(state.run_stats.get("missions_won", 0))
		var ufo_list: Array = _data.call("get_all_ufo_classes") as Array
		ufo_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("unlock_day", 0)) < float(b.get("unlock_day", 0))
		)
		var highest_idx: int = 0
		for i: int in range(ufo_list.size()):
			var uc: Dictionary = ufo_list[i] as Dictionary
			if day >= float(uc.get("unlock_day", 0)) or won >= int(uc.get("unlock_missions_won", 0)):
				highest_idx = i
		if highest_idx > 0:
			var p_pen: int = _scale_ac_penalty(highest_idx * passive_per_tier)
			state.alien_control = clampi(state.alien_control + p_pen, 0, int(_bal("alien_control.max", 100)))
			_record_peak_alien_control()
	# Quiet-cycle ET morale recovery if no UFO was downed this cycle
	if _ufos_downed_this_cycle == 0:
		var rec: int = int(_bal("victory_meters.cycle_morale_recovery_when_quiet", 2))
		if rec > 0:
			state.alien_war_exhaustion = maxi(0, state.alien_war_exhaustion - rec)
	_ufos_downed_this_cycle = 0
	events.append({
		"type": "funding_received",
		"gross": int(breakdown["gross_income"]),
		"upkeep": int(breakdown["upkeep"]),
		"net": net,
	})


func _add_exhaustion(amount: int) -> bool:
	var was_revealed: bool = bool(state.revealed_meters.get("alien_exhaustion", false))
	var target: int = state.get_exhaustion_target(_data)
	state.alien_war_exhaustion = clampi(state.alien_war_exhaustion + amount, 0, target)
	var reveal_pct: int = int(_bal("victory_meters.exhaustion_reveal_pct", 30))
	if not was_revealed and state.get_exhaustion_pct(_data) >= reveal_pct:
		state.revealed_meters["alien_exhaustion"] = true
		return true
	return false


func _record_peak_alien_control() -> void:
	state.run_stats["peak_alien_control"] = maxi(
		int(state.run_stats.get("peak_alien_control", 0)),
		state.alien_control
	)


func _make_run_ended_event(is_victory: bool, ending_id: String, reason: String) -> Dictionary:
	return {
		"type": "run_ended",
		"status": state.run_status,
		"is_victory": is_victory,
		"ending_id": ending_id,
		"reason": reason,
		"run_stats": state.run_stats.duplicate(true),
		"auto_pause": true,
	}


func _check_end_conditions(events: Array[Dictionary]) -> void:
	if state.run_status != "active":
		return
	var exh_target: int = state.get_exhaustion_target(_data)
	var ac_max: int = int(_bal("alien_control.max", 100))
	if state.alien_war_exhaustion >= exh_target:
		state.run_status = "victory_exhaustion"
		events.append(_make_run_ended_event(true, "harassment", "alien_exhaustion"))
	elif state.alien_control >= ac_max:
		state.run_status = "defeat_control"
		events.append(_make_run_ended_event(false, "alien_control", "alien_control"))
	elif state.credits <= 0 and calculate_projected_funding_net() < 0:
		state.run_status = "defeat_bankrupt"
		events.append(_make_run_ended_event(false, "bankruptcy", "bankruptcy"))
	elif state.get_active_soldiers().is_empty() and state.credits < RunState.RECRUIT_SOLDIER_COST:
		state.run_status = "defeat_squad"
		events.append(_make_run_ended_event(false, "zero_soldiers", "zero_soldiers"))


func _spawn_mission_site(
	mission_type: String,
	tier: int,
	pos: Vector2,
	continent_id: String,
	hours_remaining: float,
	expire_penalty: int,
	grid_size: int = 5
) -> Dictionary:
	var site_id: String = state.allocate_site_id()
	var site: Dictionary = {
		"id": site_id,
		"mission_type": mission_type,
		"difficulty_tier": state.difficulty_tier,
		"max_tier": clampi(tier + 1, 1, 4),
		"grid_size": clampi(grid_size, 5, 8),
		"pos": pos,
		"continent_id": continent_id,
		"hours_remaining": hours_remaining,
		"expire_penalty": expire_penalty,
	}
	state.mission_sites.append(site)
	return site


func _remove_ufo(ufo_id: String) -> void:
	for i: int in range(state.ufos.size() - 1, -1, -1):
		if str(state.ufos[i].get("id", "")) == ufo_id:
			state.ufos.remove_at(i)


func _remove_mission_site(site_id: String) -> void:
	for i: int in range(state.mission_sites.size() - 1, -1, -1):
		if str(state.mission_sites[i].get("id", "")) == site_id:
			state.mission_sites.remove_at(i)


func _contains_auto_pause(events: Array[Dictionary]) -> bool:
	for ev: Dictionary in events:
		if bool(ev.get("auto_pause", false)):
			return true
	return false


func _roll_next_ufo_delay() -> float:
	var d_cfg: Dictionary = _diff_cfg()
	var base_interval: float = float(d_cfg.get("ufo_spawn_interval_hours", 44.0))
	return _rng.randf_range(base_interval * 0.85, base_interval * 1.15)


func _bal(path: String, default_val: Variant) -> Variant:
	if _data != null and _data.has_method("get_balance_value"):
		return _data.call("get_balance_value", path, default_val)
	return default_val


func _diff_cfg() -> Dictionary:
	if _data != null and _data.has_method("get_difficulty_config"):
		return _data.call("get_difficulty_config", state.difficulty_tier) as Dictionary
	return {}


func _scale_ac_penalty(raw_pen: int) -> int:
	if raw_pen <= 0:
		return 0
	var mult: float = float(_diff_cfg().get("alien_control_gain_multiplier", 1.0))
	return maxi(1, roundi(float(raw_pen) * mult))
