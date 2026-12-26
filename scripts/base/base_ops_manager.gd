# res://scripts/base/base_ops_manager.gd
# Pure manager for Global Staff Pools, Shared Research Lab, Shared Workshop,
# and Base Facility Construction (GDD v1.1 Sections 5, 6, 7).
class_name BaseOpsManager
extends RefCounted

var _data: Node


func _init(game_data: Node = null) -> void:
	_data = game_data


# ------------------------------------------------------------------------------
# Global Staff Pools & Capacity
# ------------------------------------------------------------------------------

func get_scientist_capacity(state: RunState) -> int:
	var cap: int = 0
	for b: Dictionary in state.bases:
		if (b.get("facilities", []) as Array).has("research_lab"):
			cap += RunState.SCIENTISTS_PER_LAB
	return maxi(cap, 0)


func get_technician_capacity(state: RunState) -> int:
	var cap: int = 0
	for b: Dictionary in state.bases:
		if (b.get("facilities", []) as Array).has("workshop"):
			cap += RunState.TECHNICIANS_PER_WORKSHOP
	return maxi(cap, 0)


func get_allocated_scientists(state: RunState) -> int:
	var total: int = 0
	for tech_id: Variant in state.active_research:
		var proj: Dictionary = state.active_research[tech_id] as Dictionary
		total += int(proj.get("scientists", 0))
	return total


func get_idle_scientists(state: RunState) -> int:
	return maxi(0, state.scientists - get_allocated_scientists(state))


func get_allocated_technicians(state: RunState) -> int:
	var total: int = 0
	for order: Dictionary in state.manufacturing_queue:
		total += int(order.get("technicians", 0))
	return total


func get_idle_technicians(state: RunState) -> int:
	return maxi(0, state.technicians - get_allocated_technicians(state))


func hire_scientist(state: RunState) -> Dictionary:
	if state.scientists >= get_scientist_capacity(state):
		return {"ok": false, "reason_key": "base.error.scientist_cap"}
	if state.credits < RunState.SCIENTIST_HIRE_COST:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_credits"}
	state.credits -= RunState.SCIENTIST_HIRE_COST
	state.scientists += 1
	return {"ok": true, "scientists": state.scientists}


func hire_technician(state: RunState) -> Dictionary:
	if state.technicians >= get_technician_capacity(state):
		return {"ok": false, "reason_key": "base.error.technician_cap"}
	if state.credits < RunState.TECHNICIAN_HIRE_COST:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_credits"}
	state.credits -= RunState.TECHNICIAN_HIRE_COST
	state.technicians += 1
	return {"ok": true, "technicians": state.technicians}


# ------------------------------------------------------------------------------
# Shared Research Lab (Parallel Projects + Probabilistic Hourly Breakthroughs)
# ------------------------------------------------------------------------------

func get_visible_technologies(state: RunState) -> Array[Dictionary]:
	var available: Array[Dictionary] = []
	if _data == null or not _data.has_method("get_available_technologies"):
		return available
	var raw_list: Array[Dictionary] = _data.get_available_technologies(
		state.researched_tech_ids,
		state.obtained_alien_tech_ids
	)
	for tech: Dictionary in raw_list:
		var tid: String = str(tech.get("id", ""))
		if state.researched_tech_ids.has(tid):
			continue
		available.append(tech)
	available.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("complexity", 50)) < int(b.get("complexity", 50))
	)
	return available


func is_tech_available(state: RunState, tech_id: String) -> bool:
	for t: Dictionary in get_visible_technologies(state):
		if str(t.get("id", "")) == tech_id:
			return true
	return false


func start_or_update_research(state: RunState, tech_id: String, scientists_assigned: int) -> Dictionary:
	if state.researched_tech_ids.has(tech_id):
		return {"ok": false, "reason_key": "base.error.tech_already_done"}
	if not is_tech_available(state, tech_id):
		return {"ok": false, "reason_key": "base.error.tech_locked"}

	var desired: int = maxi(0, scientists_assigned)
	var current_assigned: int = 0
	if state.active_research.has(tech_id):
		current_assigned = int((state.active_research[tech_id] as Dictionary).get("scientists", 0))
	var others_assigned: int = get_allocated_scientists(state) - current_assigned
	if others_assigned + desired > state.scientists:
		return {"ok": false, "reason_key": "base.error.not_enough_scientists"}

	if state.active_research.has(tech_id):
		var proj: Dictionary = state.active_research[tech_id] as Dictionary
		proj["scientists"] = desired
		if desired == 0 and float(proj.get("hours_spent", 0.0)) <= 0.0:
			state.active_research.erase(tech_id)
	elif desired > 0:
		state.active_research[tech_id] = {
			"scientists": desired,
			"hours_spent": 0.0,
		}
	return {"ok": true, "tech_id": tech_id, "scientists": desired}


func get_research_breakthrough_info(state: RunState, tech_id: String) -> Dictionary:
	var proj: Dictionary = state.active_research.get(tech_id, {}) as Dictionary
	var sci: int = int(proj.get("scientists", 0))
	var hrs: float = float(proj.get("hours_spent", 0.0))
	var chance: float = 0.0
	var label: String = "Low"
	if _data != null and _data.has_method("calculate_hourly_breakthrough_chance"):
		chance = float(_data.call("calculate_hourly_breakthrough_chance", tech_id, sci, hrs))
		label = str(_data.call("get_breakthrough_label", chance))
	return {
		"tech_id": tech_id,
		"scientists": sci,
		"hours_spent": hrs,
		"chance": chance,
		"label": label,
	}


func tick_research_hour(state: RunState, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if state.active_research.is_empty():
		return events

	var completed_ids: Array[String] = []
	var active_keys: Array = state.active_research.keys()
	for raw_tid: Variant in active_keys:
		var tech_id: String = str(raw_tid)
		var proj: Dictionary = state.active_research[tech_id] as Dictionary
		var sci: int = int(proj.get("scientists", 0))
		if sci <= 0:
			continue
		var hrs: float = float(proj.get("hours_spent", 0.0)) + 1.0
		proj["hours_spent"] = hrs
		var chance: float = 0.0
		if _data != null and _data.has_method("calculate_hourly_breakthrough_chance"):
			chance = float(_data.call("calculate_hourly_breakthrough_chance", tech_id, sci, hrs))
		if rng.randf() <= chance:
			completed_ids.append(tech_id)

	for tech_id: String in completed_ids:
		state.active_research.erase(tech_id)
		if not state.researched_tech_ids.has(tech_id):
			state.researched_tech_ids.append(tech_id)
		var tech_def: Dictionary = _data.call("get_technology", tech_id) if _data != null else {}
		var unlocks: Dictionary = tech_def.get("unlocks", {}) as Dictionary
		_apply_global_effects(state, unlocks.get("global_effects", []) as Array)
		events.append({
			"type": "research_completed",
			"tech_id": tech_id,
			"tech_name": str(tech_def.get("name", tech_id)),
			"auto_pause": true,
		})
		_check_special_mission_unlocks(state, events)

	return events


func check_special_mission_unlocks(state: RunState, events: Array[Dictionary]) -> void:
	_check_special_mission_unlocks(state, events)


func _apply_global_effects(state: RunState, effects: Array) -> void:
	for raw_eff: Variant in effects:
		var eff: String = str(raw_eff)
		if not state.active_global_effects.has(eff):
			state.active_global_effects.append(eff)
		match eff:
			"reveal_diplomatic_trust_meter":
				state.revealed_meters["diplomatic_trust"] = true
			"reveal_exhaustion_meter":
				state.revealed_meters["alien_exhaustion"] = true


func _check_special_mission_unlocks(state: RunState, events: Array[Dictionary]) -> void:
	# Mothership finale unlocked via global_effect OR researched tech AND assault shuttle built
	var mil_ready: bool = state.active_global_effects.has("unlock_military_finale") or state.researched_tech_ids.has("mothership_coordinates")
	if mil_ready and state.built_special_craft.has("star_breacher_shuttle"):
		if not _has_mission_site_type(state, "mothership_finale"):
			var site_id: String = state.allocate_site_id()
			var ms_grid: int = int(_data.call("get_balance_value", "special_mission_grids.mothership_finale", 8)) if (_data != null and _data.has_method("get_balance_value")) else 8
			state.mission_sites.append({
				"id": site_id,
				"mission_type": "mothership_finale",
				"difficulty_tier": state.difficulty_tier,
				"max_tier": 4,
				"grid_size": ms_grid,
				"pos": Vector2(0.50, 0.10),
				"continent_id": "europe",
				"hours_remaining": 999.0,
				"expire_penalty": 0,
			})
			events.append({"type": "special_mission_unlocked", "mission_type": "mothership_finale", "site_id": site_id, "auto_pause": true})

	# Peace Summit unlocked via global_effect OR researched tech AND diplomatic_trust >= peace_summit_trust_pct (80%)
	var dip_ready: bool = state.active_global_effects.has("unlock_peace_summit_when_trust_80") or state.researched_tech_ids.has("galactic_cultural_exchange")
	var peace_pct: int = int(_data.call("get_balance_value", "victory_meters.peace_summit_trust_pct", 80)) if (_data != null and _data.has_method("get_balance_value")) else 80
	if dip_ready and state.get_diplomatic_trust_pct(_data) >= peace_pct:
		if not _has_mission_site_type(state, "peace_summit"):
			var site_id: String = state.allocate_site_id()
			var ps_grid: int = int(_data.call("get_balance_value", "special_mission_grids.peace_summit", 7)) if (_data != null and _data.has_method("get_balance_value")) else 7
			state.mission_sites.append({
				"id": site_id,
				"mission_type": "peace_summit",
				"difficulty_tier": state.difficulty_tier,
				"max_tier": 3,
				"grid_size": ps_grid,
				"pos": Vector2(0.52, 0.34),
				"continent_id": "europe",
				"hours_remaining": 999.0,
				"expire_penalty": 0,
			})
			events.append({"type": "special_mission_unlocked", "mission_type": "peace_summit", "site_id": site_id, "auto_pause": true})


func _has_mission_site_type(state: RunState, m_type: String) -> bool:
	for s: Dictionary in state.mission_sites:
		if str(s.get("mission_type", "")) == m_type:
			return true
	return false


# ------------------------------------------------------------------------------
# Shared Workshop (Manufacturing -> Global Storage)
# ------------------------------------------------------------------------------

func get_unlocked_manufacturables(state: RunState) -> Array[Dictionary]:
	var unlocked_ids: Array[String] = []
	if _data == null:
		return []
	# Starter-unlocked Earth material synthesis recipes come first
	var m_map: Dictionary = _data.get("manufacturables_by_id") as Dictionary
	var starter_ids: Array[String] = []
	for raw_mid: Variant in m_map:
		var mid: String = str(raw_mid)
		var m_def: Dictionary = m_map[raw_mid] as Dictionary
		if bool(m_def.get("starter_unlocked", false)):
			starter_ids.append(mid)
	starter_ids.sort()
	for sid: String in starter_ids:
		if not unlocked_ids.has(sid):
			unlocked_ids.append(sid)
	for tech_id: String in state.researched_tech_ids:
		var tech: Dictionary = _data.call("get_technology", tech_id) as Dictionary
		var unlocks: Dictionary = tech.get("unlocks", {}) as Dictionary
		for raw_mid: Variant in unlocks.get("manufacturables", []):
			var mid: String = str(raw_mid)
			if not unlocked_ids.has(mid):
				unlocked_ids.append(mid)
	var out: Array[Dictionary] = []
	for mid: String in unlocked_ids:
		var item: Dictionary = _data.call("get_manufacturable", mid) as Dictionary
		if not item.is_empty():
			out.append(item)
	return out


func is_manufacturable_unlocked(state: RunState, manuf_id: String) -> bool:
	for item: Dictionary in get_unlocked_manufacturables(state):
		if str(item.get("id", "")) == manuf_id:
			return true
	return false


func get_hangar_capacity(state: RunState) -> int:
	var cap: int = 0
	for b: Dictionary in state.bases:
		if (b.get("facilities", []) as Array).has("pilot_hangar"):
			cap += RunState.PILOTS_PER_HANGAR
	return cap


func get_total_operational_fighters(state: RunState) -> int:
	var count: int = 0
	for f: Dictionary in state.fighters:
		if str(f.get("status", "ready")) != "destroyed":
			count += 1
	return count


func get_queued_interceptor_count(state: RunState) -> int:
	if _data == null:
		return 0
	var total: int = 0
	for order: Dictionary in state.manufacturing_queue:
		var mid: String = str(order.get("manuf_id", ""))
		var mdef: Dictionary = _data.call("get_manufacturable", mid) as Dictionary
		if str(mdef.get("category", "")) == "craft":
			var hull_id: String = str((mdef.get("stats", {}) as Dictionary).get("interceptor_hull_id", ""))
			if not hull_id.is_empty():
				total += maxi(0, int(order.get("remaining_qty", 0)))
	return total


func start_manufacturing(
	state: RunState,
	manuf_id: String,
	quantity: int,
	technicians_assigned: int,
	target_base_id: String = ""
) -> Dictionary:
	if not is_manufacturable_unlocked(state, manuf_id):
		return {"ok": false, "reason_key": "base.error.blueprint_locked"}
	if quantity <= 0:
		return {"ok": false, "reason_key": "base.error.invalid_quantity"}
	var desired_techs: int = maxi(1, technicians_assigned)
	if get_allocated_technicians(state) + desired_techs > state.technicians:
		return {"ok": false, "reason_key": "base.error.not_enough_technicians"}

	var resolved_target_base: String = ""
	var item: Dictionary = _data.call("get_manufacturable", manuf_id) as Dictionary
	if str(item.get("category", "")) == "craft":
		var stats_c: Dictionary = item.get("stats", {}) as Dictionary
		var hull_id: String = str(stats_c.get("interceptor_hull_id", ""))
		var is_transport: bool = bool(stats_c.get("is_transport", false))
		if not hull_id.is_empty():
			if not target_base_id.is_empty():
				var tb: Dictionary = state.get_base(target_base_id)
				if tb.is_empty() or not (tb.get("facilities", []) as Array).has("pilot_hangar"):
					return {"ok": false, "reason_key": "base.error.target_base_needs_hangar"}
				var used_at_tb: int = _count_base_fighters_and_queued(state, target_base_id)
				if used_at_tb + quantity > RunState.PILOTS_PER_HANGAR:
					return {"ok": false, "reason_key": "base.error.hangar_full"}
				resolved_target_base = target_base_id
			else:
				resolved_target_base = _pick_hangar_base_id(state)
			if get_total_operational_fighters(state) + get_queued_interceptor_count(state) + quantity > get_hangar_capacity(state):
				return {"ok": false, "reason_key": "base.error.hangar_full"}
		elif is_transport:
			if not target_base_id.is_empty():
				var tb2: Dictionary = state.get_base(target_base_id)
				if tb2.is_empty() or not (tb2.get("facilities", []) as Array).has("pilot_hangar"):
					return {"ok": false, "reason_key": "base.error.target_base_needs_hangar"}
				resolved_target_base = target_base_id
			else:
				resolved_target_base = _pick_any_hangar_base_id(state)
				if resolved_target_base.is_empty():
					return {"ok": false, "reason_key": "base.error.target_base_needs_hangar"}
	var cost: Dictionary = item.get("cost", {}) as Dictionary
	var total_cr: int = int(cost.get("credits", 0)) * quantity
	if state.credits < total_cr:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_credits"}
	for rk: Variant in cost:
		var key_str: String = str(rk)
		if key_str == "credits":
			continue
		var need: int = int(cost[rk]) * quantity
		if int(state.resources.get(key_str, 0)) < need:
			return {"ok": false, "reason_key": "base.error.not_enough_resources"}

	# Deduct upfront Credits & Resources
	state.credits -= total_cr
	for rk: Variant in cost:
		var key_str: String = str(rk)
		if key_str == "credits":
			continue
		state.resources[key_str] = int(state.resources.get(key_str, 0)) - (int(cost[rk]) * quantity)

	var order_id: String = state.allocate_order_id()
	state.manufacturing_queue.append({
		"order_id": order_id,
		"manuf_id": manuf_id,
		"remaining_qty": quantity,
		"total_qty": quantity,
		"batch_quantity": maxi(1, int(item.get("batch_quantity", 1))),
		"technicians": desired_techs,
		"progress_hours": 0.0,
		"work_hours": maxf(1.0, float(item.get("work_hours", 8.0))),
		"target_base_id": resolved_target_base,
	})
	return {"ok": true, "order_id": order_id}


func adjust_manufacturing_technicians(state: RunState, order_id: String, technicians_assigned: int) -> Dictionary:
	var target: Dictionary = {}
	for order: Dictionary in state.manufacturing_queue:
		if str(order.get("order_id", "")) == order_id:
			target = order
			break
	if target.is_empty():
		return {"ok": false, "reason_key": "base.error.order_not_found"}

	var desired: int = maxi(0, technicians_assigned)
	var current_t: int = int(target.get("technicians", 0))
	if (get_allocated_technicians(state) - current_t) + desired > state.technicians:
		return {"ok": false, "reason_key": "base.error.not_enough_technicians"}
	target["technicians"] = desired
	return {"ok": true, "technicians": desired}


func cancel_manufacturing(state: RunState, order_id: String) -> Dictionary:
	var idx: int = -1
	for i: int in range(state.manufacturing_queue.size()):
		if str(state.manufacturing_queue[i].get("order_id", "")) == order_id:
			idx = i
			break
	if idx == -1:
		return {"ok": false, "reason_key": "base.error.order_not_found"}

	var order: Dictionary = state.manufacturing_queue[idx]
	var rem_qty: int = int(order.get("remaining_qty", 0))
	var manuf_id: String = str(order.get("manuf_id", ""))
	if _data != null and rem_qty > 0:
		var item: Dictionary = _data.call("get_manufacturable", manuf_id) as Dictionary
		var cost: Dictionary = item.get("cost", {}) as Dictionary
		state.credits += int(cost.get("credits", 0)) * rem_qty
		for rk: Variant in cost:
			var key_str: String = str(rk)
			if key_str == "credits":
				continue
			state.resources[key_str] = int(state.resources.get(key_str, 0)) + (int(cost[rk]) * rem_qty)

	state.manufacturing_queue.remove_at(idx)
	return {"ok": true, "refunded_qty": rem_qty}


func tick_manufacturing(state: RunState, delta_hours: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if delta_hours <= 0.0 or state.manufacturing_queue.is_empty():
		return events

	var speed_mult: float = 1.15 if state.active_global_effects.has("workshop_speed_plus_15_pct") else 1.0
	var done_indices: Array[int] = []
	for i: int in range(state.manufacturing_queue.size()):
		var order: Dictionary = state.manufacturing_queue[i]
		var techs: int = int(order.get("technicians", 0))
		if techs <= 0:
			continue
		var prog: float = float(order.get("progress_hours", 0.0)) + (float(techs) * delta_hours * speed_mult)
		var work_hrs: float = maxf(1.0, float(order.get("work_hours", 8.0)))
		var rem_qty: int = int(order.get("remaining_qty", 1))
		var batch_qty: int = maxi(1, int(order.get("batch_quantity", 1)))
		var manuf_id: String = str(order.get("manuf_id", ""))
		var manuf_def: Dictionary = _data.call("get_manufacturable", manuf_id) as Dictionary if _data != null else {}
		var is_material: bool = str(manuf_def.get("category", "")) == "material"
		var yields_res: String = str((manuf_def.get("stats", {}) as Dictionary).get("yields_resource", "")) if is_material else ""
		var craft_stats: Dictionary = (manuf_def.get("stats", {}) as Dictionary) if str(manuf_def.get("category", "")) == "craft" else {}
		var craft_hull_id: String = str(craft_stats.get("interceptor_hull_id", ""))
		var craft_is_transport: bool = bool(craft_stats.get("is_transport", false))

		while prog >= work_hrs - 0.0001 and rem_qty > 0:
			prog -= work_hrs
			rem_qty -= 1
			if is_material and not yields_res.is_empty():
				state.resources[yields_res] = int(state.resources.get(yields_res, 0)) + batch_qty
				events.append({
					"type": "manufacturing_completed",
					"manuf_id": manuf_id,
					"delivered_resource": yields_res,
					"quantity": batch_qty,
				})
			elif not craft_hull_id.is_empty():
				var ord_base: String = str(order.get("target_base_id", ""))
				var target_base_id: String = ord_base if (_is_valid_hangar_base_with_room(state, ord_base)) else _pick_hangar_base_id(state)
				var new_fighter: Dictionary = state.add_fighter_from_hull(craft_hull_id, target_base_id, _data)
				events.append({
					"type": "craft_built",
					"manuf_id": manuf_id,
					"hull_id": craft_hull_id,
					"fighter_id": str(new_fighter.get("id", "")),
					"base_id": target_base_id,
					"quantity": 1,
				})
			elif craft_is_transport:
				var ord_tb: String = str(order.get("target_base_id", ""))
				var dest_b: String = ord_tb if (_base_has_hangar(state, ord_tb)) else _pick_any_hangar_base_id(state)
				if dest_b.is_empty():
					dest_b = "base_hq"
				var new_tr: Dictionary = state.add_transport(dest_b)
				events.append({
					"type": "craft_built",
					"manuf_id": manuf_id,
					"transport_id": str(new_tr.get("id", "")),
					"base_id": dest_b,
					"quantity": 1,
				})
			else:
				state.storage[manuf_id] = int(state.storage.get(manuf_id, 0)) + batch_qty
				if manuf_id == "star_breacher_shuttle" and not state.built_special_craft.has(manuf_id):
					state.built_special_craft.append(manuf_id)
				events.append({
					"type": "manufacturing_completed",
					"manuf_id": manuf_id,
					"quantity": batch_qty,
				})
			_check_special_mission_unlocks(state, events)

		order["progress_hours"] = prog
		order["remaining_qty"] = rem_qty
		if rem_qty <= 0:
			done_indices.append(i)

	for j: int in range(done_indices.size() - 1, -1, -1):
		state.manufacturing_queue.remove_at(done_indices[j])
	return events


func get_hangar_bases_status(state: RunState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b: Dictionary in state.bases:
		if not (b.get("facilities", []) as Array).has("pilot_hangar"):
			continue
		var bid: String = str(b.get("id", ""))
		out.append({
			"base_id": bid,
			"used_bays": _count_base_fighters_and_queued(state, bid),
			"max_bays": RunState.PILOTS_PER_HANGAR,
		})
	return out


func _base_has_hangar(state: RunState, base_id: String) -> bool:
	if base_id.is_empty():
		return false
	var b: Dictionary = state.get_base(base_id)
	return not b.is_empty() and (b.get("facilities", []) as Array).has("pilot_hangar")


func _is_valid_hangar_base_with_room(state: RunState, base_id: String) -> bool:
	if not _base_has_hangar(state, base_id):
		return false
	var count: int = 0
	for f: Dictionary in state.fighters:
		if str(f.get("base_id", "")) == base_id and str(f.get("status", "ready")) != "destroyed":
			count += 1
	return count < RunState.PILOTS_PER_HANGAR


func _count_base_fighters_and_queued(state: RunState, base_id: String) -> int:
	var count: int = 0
	for f: Dictionary in state.fighters:
		if str(f.get("base_id", "")) == base_id and str(f.get("status", "ready")) != "destroyed":
			count += 1
	for xf: Dictionary in state.transfers:
		if str(xf.get("entity_kind", "")) == "fighter" and str(xf.get("to_base_id", "")) == base_id:
			count += 1
	for order: Dictionary in state.manufacturing_queue:
		if str(order.get("target_base_id", "")) != base_id:
			continue
		var mid: String = str(order.get("manuf_id", ""))
		var mdef: Dictionary = _data.call("get_manufacturable", mid) as Dictionary if _data != null else {}
		if str(mdef.get("category", "")) == "craft":
			var hid: String = str((mdef.get("stats", {}) as Dictionary).get("interceptor_hull_id", ""))
			if not hid.is_empty():
				count += maxi(0, int(order.get("remaining_qty", 0)))
	return count


func _pick_any_hangar_base_id(state: RunState) -> String:
	for b: Dictionary in state.bases:
		if (b.get("facilities", []) as Array).has("pilot_hangar"):
			return str(b.get("id", ""))
	return ""


func _pick_hangar_base_id(state: RunState) -> String:
	for b: Dictionary in state.bases:
		var bid: String = str(b.get("id", "base_hq"))
		if _is_valid_hangar_base_with_room(state, bid):
			return bid
	return "base_hq"


# ------------------------------------------------------------------------------
# Base Facilities Construction (with -10% cost discount global effect)
# ------------------------------------------------------------------------------

func get_facility_cost(state: RunState, facility_id: String) -> Dictionary:
	if not RunState.FACILITY_SPECS.has(facility_id):
		return {}
	var spec: Dictionary = (RunState.FACILITY_SPECS[facility_id] as Dictionary).duplicate(true)
	if state.active_global_effects.has("base_build_cost_minus_10_pct"):
		spec["credits"] = maxi(1, roundi(float(spec.get("credits", 0)) * 0.90))
	return spec


func can_build_facility(state: RunState, base_id: String, facility_id: String) -> Dictionary:
	var base: Dictionary = state.get_base(base_id)
	if base.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.base_not_found"}
	if not RunState.FACILITY_SPECS.has(facility_id):
		return {"ok": false, "reason_key": "geoscape.error.invalid_facility"}

	var facs: Array = base.get("facilities", []) as Array
	if facs.has(facility_id):
		return {"ok": false, "reason_key": "geoscape.error.facility_exists"}

	for q: Variant in base.get("facility_queue", []):
		if str((q as Dictionary).get("facility_id", "")) == facility_id:
			return {"ok": false, "reason_key": "geoscape.error.facility_queued"}

	var cost: Dictionary = get_facility_cost(state, facility_id)
	var req_tech: String = str(cost.get("required_tech", ""))
	if not req_tech.is_empty() and not state.researched_tech_ids.has(req_tech):
		return {"ok": false, "reason_key": "base.error.facility_needs_tech", "required_tech": req_tech}

	if state.credits < int(cost.get("credits", 0)):
		return {"ok": false, "reason_key": "geoscape.error.not_enough_credits"}
	for res_id: String in RunState.RESOURCE_IDS:
		var need: int = int(cost.get(res_id, 0))
		if need > 0 and int(state.resources.get(res_id, 0)) < need:
			return {"ok": false, "reason_key": "base.error.not_enough_resources"}
	return {"ok": true, "cost": cost}


func start_facility_construction(state: RunState, base_id: String, facility_id: String) -> Dictionary:
	var check: Dictionary = can_build_facility(state, base_id, facility_id)
	if not bool(check.get("ok", false)):
		return check

	var cost: Dictionary = check["cost"] as Dictionary
	state.credits -= int(cost.get("credits", 0))
	for res_id: String in RunState.RESOURCE_IDS:
		var need: int = int(cost.get(res_id, 0))
		if need > 0:
			state.resources[res_id] = int(state.resources.get(res_id, 0)) - need

	var base: Dictionary = state.get_base(base_id)
	var queue: Array = base.get("facility_queue", []) as Array
	var build_hours: float = float(cost.get("hours", 12.0))
	queue.append({
		"facility_id": facility_id,
		"hours_remaining": build_hours,
		"total_hours": build_hours,
	})
	base["facility_queue"] = queue
	return {"ok": true, "facility_id": facility_id, "hours": build_hours}
