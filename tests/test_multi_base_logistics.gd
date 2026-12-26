# res://tests/test_multi_base_logistics.gd
# Test-first QA suite for Pass 2 Multi-Base Logistics (GDD §6.1):
#   - Craftable Squad Transport (starter_unlocked, delivered to chosen hangar base)
#   - Destination base selector when manufacturing Interceptors & Transports
#   - Timed base-to-base transfers for soldiers, pilots, fighters & transports
#   - Double-transfer / hangar-required / capacity guards
#   - Save/Load round-trip of in-progress transfers & legacy save hydration
#   - Multi-base UI smoke across default / en / cs
extends RefCounted


func run(t: TestContext, game_data: Node) -> bool:
	_test_craftable_transport_and_target_base(t, game_data)
	_test_timed_transfers_all_kinds(t, game_data)
	_test_transfers_save_load_and_legacy(t, game_data)
	_test_multi_base_ui_smoke(t, game_data)
	return true


func _make_two_base_state(game_data: Node, give_b2_hangar: bool = true) -> RunState:
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.credits = 5000
	state.resources["steelite"] = 50
	state.resources["volt_cells"] = 50
	state.resources["titan_alloy"] = 20
	var b_res: Dictionary = state.build_new_base("north_america", Vector2(0.20, 0.30), "Eagle Base")
	if bool(b_res.get("ok", false)) and give_b2_hangar:
		var b2: Dictionary = b_res["base"] as Dictionary
		(b2["facilities"] as Array).append("pilot_hangar")
	return state


func _test_craftable_transport_and_target_base(t: TestContext, game_data: Node) -> void:
	var state_no_h: RunState = _make_two_base_state(game_data, false)
	var ops := BaseOpsManager.new(game_data)

	# craft_squad_transport starter unlocked at Hour 0
	var unlocked: Array[Dictionary] = ops.get_unlocked_manufacturables(state_no_h)
	var found_tr: Dictionary = {}
	for m: Dictionary in unlocked:
		if str(m.get("id", "")) == "craft_squad_transport":
			found_tr = m
			break
	t.expect_false(found_tr.is_empty(), "craft_squad_transport is starter_unlocked at Hour 0")
	if not found_tr.is_empty():
		t.expect_true(bool((found_tr.get("stats", {}) as Dictionary).get("is_transport", false)), "craft_squad_transport has stats.is_transport == true")
		t.expect_true(AssetLibrary.get_manufacturable_icon("craft_squad_transport", found_tr) != null, "craft_squad_transport resolves a non-null icon")

	# Targeting base_2 WITHOUT pilot_hangar fails cleanly
	var tr_fail: Dictionary = ops.start_manufacturing(state_no_h, "craft_squad_transport", 1, 2, "base_2")
	t.expect_false(bool(tr_fail.get("ok", true)), "Transport build targeting base without hangar fails")
	t.expect_eq(str(tr_fail.get("reason_key", "")), "base.error.target_base_needs_hangar", "Returns target_base_needs_hangar")

	var f_fail: Dictionary = ops.start_manufacturing(state_no_h, "craft_sky_dart_mk1", 1, 2, "base_2")
	t.expect_false(bool(f_fail.get("ok", true)), "Interceptor build targeting base without hangar fails")
	t.expect_eq(str(f_fail.get("reason_key", "")), "base.error.target_base_needs_hangar", "Interceptor returns target_base_needs_hangar")

	# Now WITH pilot_hangar on base_2: both deliver directly to base_2
	var state: RunState = _make_two_base_state(game_data, true)
	var b2_pos: Vector2 = state.get_base("base_2")["pos"] as Vector2
	var tr_count_before: int = state.transports.size()
	var f_count_before: int = state.fighters.size()

	var tr_ok: Dictionary = ops.start_manufacturing(state, "craft_squad_transport", 1, 3, "base_2")
	t.expect_true(bool(tr_ok.get("ok", false)), "Transport build targeting hangar base_2 succeeds")
	var f_ok: Dictionary = ops.start_manufacturing(state, "craft_sky_dart_mk1", 1, 2, "base_2")
	t.expect_true(bool(f_ok.get("ok", false)), "Interceptor build targeting hangar base_2 succeeds")

	var evs: Array[Dictionary] = ops.tick_manufacturing(state, 12.0)
	t.expect_eq(state.transports.size(), tr_count_before + 1, "New transport added")
	t.expect_eq(state.fighters.size(), f_count_before + 1, "New fighter added")

	var new_tr: Dictionary = state.transports[state.transports.size() - 1]
	t.expect_eq(str(new_tr.get("base_id", "")), "base_2", "Built transport stationed at base_2")
	t.expect_eq(str(new_tr.get("status", "")), "ready", "Built transport starts ready")
	t.expect_eq(new_tr.get("pos", Vector2.ZERO) as Vector2, b2_pos, "Built transport placed at base_2 position")

	var new_f: Dictionary = state.fighters[state.fighters.size() - 1]
	t.expect_eq(str(new_f.get("base_id", "")), "base_2", "Built interceptor stationed at base_2")
	t.expect_eq(new_f.get("pos", Vector2.ZERO) as Vector2, b2_pos, "Built interceptor placed at base_2 position")

	var saw_tr_ev: bool = false
	for ev: Dictionary in evs:
		if str(ev.get("type", "")) == "craft_built" and str(ev.get("manuf_id", "")) == "craft_squad_transport":
			saw_tr_ev = true
	t.expect_true(saw_tr_ev, "tick_manufacturing emits craft_built event for transport")


func _test_timed_transfers_all_kinds(t: TestContext, game_data: Node) -> void:
	var state: RunState = _make_two_base_state(game_data, true)
	var state_no_h: RunState = _make_two_base_state(game_data, false)
	var roster := RosterManager.new(game_data)
	var sim := GeoscapeSim.new(state, game_data)
	sim.auto_spawning_enabled = false

	t.expect_true(roster.has_method("start_transfer"), "RosterManager exposes start_transfer()")
	if not roster.has_method("start_transfer"):
		return

	# Same-base guard
	var same_res: Dictionary = roster.call("start_transfer", state, "soldier", "rex", "base_hq") as Dictionary
	t.expect_false(bool(same_res.get("ok", true)), "Same-base transfer rejected")
	t.expect_eq(str(same_res.get("reason_key", "")), "base.error.same_base", "Returns same_base")

	# Pilot / fighter / transport rejected if target lacks pilot_hangar
	var p_noh: Dictionary = roster.call("start_transfer", state_no_h, "pilot", "vega", "base_2") as Dictionary
	t.expect_false(bool(p_noh.get("ok", true)), "Pilot transfer to base without hangar rejected")
	var f_noh: Dictionary = roster.call("start_transfer", state_no_h, "fighter", "fighter_1", "base_2") as Dictionary
	t.expect_false(bool(f_noh.get("ok", true)), "Fighter transfer to base without hangar rejected")
	var t_noh: Dictionary = roster.call("start_transfer", state_no_h, "transport", "transport_1", "base_2") as Dictionary
	t.expect_false(bool(t_noh.get("ok", true)), "Transport transfer to base without hangar rejected")

	# 1. Soldier transfer (Rex -> base_2)
	var rex: Dictionary = state.get_soldier("rex")
	var s_res: Dictionary = roster.call("start_transfer", state, "soldier", "rex", "base_2") as Dictionary
	t.expect_true(bool(s_res.get("ok", false)), "Soldier transfer succeeds")
	t.expect_true(bool(rex.get("in_transit", false)), "Rex marked in_transit")
	t.expect_eq(str(rex.get("assignment", "")), "duty", "Transferring soldier reset to duty")

	var active_hq: Array[Dictionary] = state.get_active_soldiers("base_hq")
	var rex_in_hq: bool = false
	for u: Dictionary in active_hq:
		if str(u.get("id", "")) == "rex":
			rex_in_hq = true
	t.expect_false(rex_in_hq, "In-transit soldier excluded from base_hq active soldiers")

	# Double-transfer guard
	var dbl_res: Dictionary = roster.call("start_transfer", state, "soldier", "rex", "base_2") as Dictionary
	t.expect_false(bool(dbl_res.get("ok", true)), "Double transfer rejected")
	t.expect_eq(str(dbl_res.get("reason_key", "")), "base.error.already_in_transit", "Returns already_in_transit")

	# 2. Fighter transfer (fighter_1 -> base_2, detaches Vega at HQ)
	var f1: Dictionary = state.get_fighter("fighter_1")
	roster.assign_pilot_to_fighter(state, f1, "vega")
	var f_res: Dictionary = roster.call("start_transfer", state, "fighter", "fighter_1", "base_2") as Dictionary
	t.expect_true(bool(f_res.get("ok", false)), "Fighter transfer succeeds")
	t.expect_eq(str(f1.get("status", "")), "transferring", "Transferring fighter status == 'transferring'")
	t.expect_eq(str(f1.get("pilot_id", "")), "", "Fighter transfer detaches assigned pilot at origin base")
	t.expect_eq(str(state.get_pilot("vega").get("assigned_fighter_id", "")), "", "Vega unassigned cleanly")

	# 3. Pilot transfer (vega -> base_2)
	var p_res: Dictionary = roster.call("start_transfer", state, "pilot", "vega", "base_2") as Dictionary
	t.expect_true(bool(p_res.get("ok", false)), "Pilot transfer succeeds")
	t.expect_true(bool(state.get_pilot("vega").get("in_transit", false)), "Vega marked in_transit")

	# 4. Transport transfer (transport_1 -> base_2)
	var tr1: Dictionary = state.get_transport("transport_1")
	var tr_res: Dictionary = roster.call("start_transfer", state, "transport", "transport_1", "base_2") as Dictionary
	t.expect_true(bool(tr_res.get("ok", false)), "Transport transfer succeeds")
	t.expect_eq(str(tr1.get("status", "")), "transferring", "Transport marked transferring")

	# Advance past travel hours -> all 4 arrive at base_2
	var travel_h: float = float(s_res.get("hours", 12.0)) + 2.0
	var evs: Array[Dictionary] = sim.advance_hours(travel_h)
	var completed_count: int = 0
	for ev: Dictionary in evs:
		if str(ev.get("type", "")) == "transfer_completed":
			completed_count += 1
	t.expect_eq(completed_count, 4, "All 4 transfers complete and emit transfer_completed")
	t.expect_eq((state.get("transfers") as Array).size(), 0, "state.transfers empty after arrival")
	t.expect_eq(str(state.get_soldier("rex").get("base_id", "")), "base_2", "Rex stationed at base_2")
	t.expect_false(bool(state.get_soldier("rex").get("in_transit", false)), "Rex no longer in_transit")
	t.expect_eq(str(state.get_pilot("vega").get("base_id", "")), "base_2", "Vega stationed at base_2")
	t.expect_eq(str(state.get_fighter("fighter_1").get("base_id", "")), "base_2", "fighter_1 stationed at base_2")
	t.expect_eq(str(state.get_fighter("fighter_1").get("status", "")), "ready", "fighter_1 ready on arrival")
	t.expect_eq(str(state.get_transport("transport_1").get("base_id", "")), "base_2", "transport_1 stationed at base_2")
	t.expect_eq(str(state.get_transport("transport_1").get("status", "")), "ready", "transport_1 ready on arrival")


func _test_transfers_save_load_and_legacy(t: TestContext, game_data: Node) -> void:
	var state: RunState = _make_two_base_state(game_data, true)
	var roster := RosterManager.new(game_data)
	if not roster.has_method("start_transfer"):
		return
	roster.call("start_transfer", state, "soldier", "rex", "base_2")
	var saved: Dictionary = state.to_save_dict()
	t.expect_has_key(saved, "transfers", "to_save_dict persists transfers")

	var loaded: RunState = RunState.from_save_dict(saved, {}, game_data)
	t.expect_eq((loaded.get("transfers") as Array).size(), 1, "from_save_dict restores active transfer")
	t.expect_true(bool(loaded.get_soldier("rex").get("in_transit", false)), "from_save_dict preserves Rex in_transit")

	# Legacy save without transfers key hydrates safely
	saved.erase("transfers")
	var legacy: RunState = RunState.from_save_dict(saved, {}, game_data)
	t.expect_eq((legacy.get("transfers") as Array).size(), 0, "Legacy save hydrates transfers to []")


func _test_multi_base_ui_smoke(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = _make_two_base_state(game_data, true)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	for scene_path: String in [
		"res://scenes/base/soldiers_screen.tscn",
		"res://scenes/base/interceptors_screen.tscn",
	]:
		var packed: PackedScene = ResourceLoader.load(scene_path) as PackedScene
		t.expect_true(packed != null, scene_path + " loads")
		if packed == null:
			continue
		var screen: Control = packed.instantiate() as Control
		tree.root.add_child(screen)
		screen.call("setup_screen", state, ops, roster, "base_hq")
		for lc: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", lc)
			screen.call("refresh_all")
		tree.root.remove_child(screen)
		screen.free()

	var m_packed: PackedScene = ResourceLoader.load("res://scenes/base/new_production_modal.tscn") as PackedScene
	if m_packed != null:
		var modal: Control = m_packed.instantiate() as Control
		tree.root.add_child(modal)
		modal.call("open_modal", state, ops)
		modal.call("select_category", "craft")
		modal.call("select_blueprint", "craft_squad_transport")
		if modal.has_method("select_target_base"):
			modal.call("select_target_base", "base_2")
		var btn: Button = modal.call("get_start_button") as Button
		t.expect_true(btn != null and not btn.disabled, "NewProductionModal allows queuing craft_squad_transport for base_2")
		if btn != null:
			btn.pressed.emit()
		t.expect_eq(state.manufacturing_queue.size(), 1, "NewProductionModal queued craft_squad_transport")
		if not state.manufacturing_queue.is_empty():
			t.expect_eq(str((state.manufacturing_queue[0] as Dictionary).get("target_base_id", "")), "base_2", "Queued order stores target_base_id == 'base_2'")
		tree.root.remove_child(modal)
		modal.free()

	if loc != null:
		loc.call("set_locale", prev_loc)
