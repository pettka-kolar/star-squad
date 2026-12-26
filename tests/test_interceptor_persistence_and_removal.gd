# res://tests/test_interceptor_persistence_and_removal.gd
# Test-first QA suite verifying:
#   1. Pilot-to-interceptor assignments persist across return-to-base, consecutive sorties, and save/load
#   2. Unassigned earlier fighters do not steal pilots assigned to later fighters
#   3. Destroyed fighters clear both sides of pilot assignment
#   4. Save/load reconciles stale/one-sided pilot-fighter links
#   5. RosterManager.decommission_fighter() returns pods, detaches pilot, pays salvage, blocks in-flight
#   6. BaseOpsManager enforces per-hangar fighter capacity (6 per pilot_hangar) across operational + queued craft
#   7. InterceptorsScreen UI supports 2-click scrap confirmation, wreck clearing, and disables scrap in flight
extends RefCounted

const INTERCEPTORS_SCENE_PATH: String = "res://scenes/base/interceptors_screen.tscn"
const TEMP_SAVE_DIR: String = "user://qa_test_interceptor_persist"


func run(t: TestContext, game_data: Node) -> bool:
	_test_pilot_persists_across_return_to_base(t, game_data)
	_test_preassigned_pilot_not_stolen_and_persists_after_win(t, game_data)
	_test_pilot_cleared_on_fighter_destruction(t, game_data)
	_test_pilot_persists_across_save_load_and_reconciles(t, game_data)
	_test_decommission_fighter_logic(t, game_data)
	_test_hangar_capacity_enforcement(t, game_data)
	_test_interceptors_screen_decommission_ui(t, game_data)
	return true


func _make_rng(seed_val: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	return rng


func _test_pilot_persists_across_return_to_base(t: TestContext, game_data: Node) -> void:
	var state := RunState.new()
	state.init_new_run("cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data, _make_rng(42))
	var f1: Dictionary = state.get_fighter("fighter_1")
	var assign_res: Dictionary = sim.roster_manager.assign_pilot_to_fighter(state, f1, "vega")
	t.expect_true(bool(assign_res.get("ok", false)), "Assign Vega to fighter_1 succeeds")

	var ufo: Dictionary = sim.spawn_ufo("harvest", 1, Vector2(0.55, 0.28), Vector2(0.75, 0.35))
	sim.refresh_radar_detections()
	var ufo_id: String = str(ufo["id"])
	var disp: Dictionary = sim.dispatch_interceptors(ufo_id, ["fighter_1"])
	t.expect_true(bool(disp.get("ok", false)), "Dispatch fighter_1 succeeds")

	# Advance until engaged
	for _i: int in range(20):
		if str(state.get_fighter("fighter_1").get("status", "")) == "engaged":
			break
		sim.advance_hours(0.25)
	t.expect_eq(str(state.get_fighter("fighter_1").get("status", "")), "engaged", "fighter_1 reaches UFO")

	# Disengage and return home
	sim.return_fighter_to_base("fighter_1")
	for _i: int in range(30):
		if str(state.get_fighter("fighter_1").get("status", "")) == "ready":
			break
		sim.advance_hours(0.25)
	t.expect_eq(str(state.get_fighter("fighter_1").get("status", "")), "ready", "fighter_1 returned to ready")
	t.expect_eq(str(state.get_fighter("fighter_1").get("pilot_id", "")), "vega", "fighter_1 retains pilot Vega after returning to base")
	t.expect_eq(str(state.get_pilot("vega").get("assigned_fighter_id", "")), "fighter_1", "Vega retains assigned_fighter_id == fighter_1 after returning to base")


func _test_preassigned_pilot_not_stolen_and_persists_after_win(t: TestContext, game_data: Node) -> void:
	var state := RunState.new()
	state.init_new_run("cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data, _make_rng(77))
	var f3: Dictionary = state.get_fighter("fighter_3")
	sim.roster_manager.assign_pilot_to_fighter(state, f3, "buzz")

	var ufo: Dictionary = sim.spawn_ufo("scout", 1, Vector2(0.55, 0.28), Vector2(0.75, 0.35))
	sim.refresh_radar_detections()
	var ufo_id: String = str(ufo["id"])
	var opts: Array[Dictionary] = sim.get_interceptor_dispatch_options(ufo_id)
	var f2_pilot: String = ""
	var f3_pilot: String = ""
	for opt: Dictionary in opts:
		if str(opt.get("fighter_id", "")) == "fighter_2":
			f2_pilot = str(opt.get("pilot_id", ""))
		elif str(opt.get("fighter_id", "")) == "fighter_3":
			f3_pilot = str(opt.get("pilot_id", ""))
	t.expect_eq(f3_pilot, "buzz", "fighter_3 keeps pre-assigned pilot Buzz in dispatch options")
	t.expect_ne(f2_pilot, "buzz", "Unassigned fighter_2 does not steal Buzz from fighter_3")

	# Also verify winning an interception preserves pilot assignment once fighter lands
	var f1: Dictionary = state.get_fighter("fighter_1")
	sim.roster_manager.assign_pilot_to_fighter(state, f1, "vega")
	sim.dispatch_interceptors(ufo_id, ["fighter_1"])
	for _i: int in range(20):
		if str(state.get_fighter("fighter_1").get("status", "")) == "engaged":
			break
		sim.advance_hours(0.25)

	# Keep retrying until UFO is removed or craft destroyed (boost pilot gunnery to guarantee win)
	state.get_pilot("vega")["attributes"]["gunnery"] = 24
	state.get_pilot("vega")["attributes"]["systems"] = 24
	var won: bool = false
	for _attempt: int in range(6):
		var res: Dictionary = sim.resolve_fighter_interception("fighter_1", ufo_id, "pilot_laser_burst")
		if bool(res.get("ufo_removed", false)):
			won = true
			break
	t.expect_true(won, "Boosted Vega downs scout UFO")
	for _i: int in range(30):
		if str(state.get_fighter("fighter_1").get("status", "")) == "ready":
			break
		sim.advance_hours(0.25)
	t.expect_eq(str(state.get_fighter("fighter_1").get("pilot_id", "")), "vega", "fighter_1 keeps Vega after winning sortie and returning")
	t.expect_eq(str(state.get_pilot("vega").get("assigned_fighter_id", "")), "fighter_1", "Vega keeps assigned_fighter_id after winning sortie and returning")


func _test_pilot_cleared_on_fighter_destruction(t: TestContext, game_data: Node) -> void:
	var destroyed_seen: bool = false
	for seed_val: int in range(1, 50):
		var state := RunState.new()
		state.init_new_run("legend", game_data)
		var sim := GeoscapeSim.new(state, game_data, _make_rng(seed_val))
		var f1: Dictionary = state.get_fighter("fighter_1")
		var vega: Dictionary = state.get_pilot("vega")
		vega["attributes"]["gunnery"] = 1
		vega["attributes"]["evasion"] = 1
		vega["attributes"]["systems"] = 1
		f1["hp"] = 1
		sim.roster_manager.assign_pilot_to_fighter(state, f1, "vega")
		var ufo: Dictionary = sim.spawn_ufo("raid", 3, Vector2(0.52, 0.27), Vector2(0.75, 0.35))
		sim.refresh_radar_detections()
		var ufo_id: String = str(ufo["id"])
		sim.dispatch_interceptors(ufo_id, ["fighter_1"])
		f1["status"] = "engaged"
		var res: Dictionary = sim.resolve_fighter_interception("fighter_1", ufo_id, "pilot_laser_burst")
		if bool(res.get("craft_destroyed", false)):
			destroyed_seen = true
			t.expect_eq(str(state.get_fighter("fighter_1").get("pilot_id", "stale")), "", "Destroyed fighter clears pilot_id")
			t.expect_eq(str(state.get_pilot("vega").get("assigned_fighter_id", "stale")), "", "Destroyed fighter clears pilot assigned_fighter_id")
			break
	t.expect_true(destroyed_seen, "Found deterministic seed causing fighter destruction")


func _test_pilot_persists_across_save_load_and_reconciles(t: TestContext, game_data: Node) -> void:
	var sm := SaveManager.new(TEMP_SAVE_DIR)
	sm.clear_all_saves()
	var profile: Dictionary = SaveManager.create_default_profile()
	var state: RunState = RunState.create_new_run(profile, "cadet", game_data)
	var roster := RosterManager.new(game_data)
	roster.assign_pilot_to_fighter(state, state.get_fighter("fighter_2"), "vega")
	t.expect_true(sm.save_active_run(state), "save_active_run succeeds")

	var loaded_res: Dictionary = sm.load_active_run()
	t.expect_true(bool(loaded_res.get("ok", false)), "load_active_run succeeds")
	var loaded_state: RunState = RunState.from_save_dict(loaded_res["data"] as Dictionary, profile, game_data)
	t.expect_eq(str(loaded_state.get_fighter("fighter_2").get("pilot_id", "")), "vega", "Loaded fighter_2 keeps pilot Vega")
	t.expect_eq(str(loaded_state.get_pilot("vega").get("assigned_fighter_id", "")), "fighter_2", "Loaded Vega keeps assigned_fighter_id == fighter_2")
	sm.clear_all_saves()

	# Test reconciliation on corrupted/one-sided links
	var corrupt: Dictionary = state.to_save_dict()
	for raw_f: Variant in corrupt["fighters"]:
		var fd: Dictionary = raw_f as Dictionary
		if str(fd.get("id", "")) == "fighter_1":
			fd["pilot_id"] = "vega"
		elif str(fd.get("id", "")) == "fighter_2":
			fd["pilot_id"] = ""
		elif str(fd.get("id", "")) == "fighter_3":
			fd["status"] = "destroyed"
			fd["hp"] = 0
			fd["pilot_id"] = "buzz"
	for raw_p: Variant in corrupt["pilots"]:
		var pd: Dictionary = raw_p as Dictionary
		if str(pd.get("id", "")) == "vega":
			pd["assigned_fighter_id"] = ""
		elif str(pd.get("id", "")) == "buzz":
			pd["assigned_fighter_id"] = "fighter_3"
	var recon: RunState = RunState.from_save_dict(corrupt, profile, game_data)
	t.expect_eq(str(recon.get_pilot("vega").get("assigned_fighter_id", "")), "fighter_1", "Reconciliation restores one-sided pilot link to fighter_1")
	t.expect_eq(str(recon.get_fighter("fighter_3").get("pilot_id", "stale")), "", "Reconciliation clears pilot_id on destroyed fighter_3")
	t.expect_eq(str(recon.get_pilot("buzz").get("assigned_fighter_id", "stale")), "", "Reconciliation clears Buzz link to destroyed fighter_3")


func _test_decommission_fighter_logic(t: TestContext, game_data: Node) -> void:
	var state := RunState.new()
	state.init_new_run("cadet", game_data)
	var roster := RosterManager.new(game_data)

	t.expect_true(roster.has_method("decommission_fighter"), "RosterManager exposes decommission_fighter()")
	t.expect_true(roster.has_method("get_fighter_salvage_value"), "RosterManager exposes get_fighter_salvage_value()")
	if not roster.has_method("decommission_fighter") or not roster.has_method("get_fighter_salvage_value"):
		return

	state.storage["fighter_laser_pod"] = 1
	state.storage["fighter_jammer_pod"] = 1
	var f1: Dictionary = state.get_fighter("fighter_1")
	roster.install_fighter_upgrade(state, f1, "fighter_laser_pod")
	roster.assign_pilot_to_fighter(state, f1, "vega")
	var cr_before: int = state.credits

	# In-flight block checks
	for busy_st: String in ["intercepting", "engaged", "returning"]:
		f1["status"] = busy_st
		var block_res: Dictionary = roster.call("decommission_fighter", state, "fighter_1") as Dictionary
		t.expect_false(bool(block_res.get("ok", true)), "Cannot decommission fighter while " + busy_st)
		t.expect_eq(str(block_res.get("reason_key", "")), "base.error.fighter_in_flight", "Correct error key for " + busy_st)
	f1["status"] = "ready"

	var scrap_res: Dictionary = roster.call("decommission_fighter", state, "fighter_1") as Dictionary
	t.expect_true(bool(scrap_res.get("ok", false)), "decommission_fighter succeeds for ready craft")
	t.expect_eq(int(scrap_res.get("refund_credits", -1)), 120, "Sky-Dart Mk.I salvage refund == 120 Cr (50% of 240)")
	t.expect_eq(state.credits, cr_before + 120, "Credits increased by salvage refund")
	t.expect_true(state.get_fighter("fighter_1").is_empty(), "fighter_1 removed from state.fighters")
	t.expect_eq(int(state.storage.get("fighter_laser_pod", 0)), 1, "Installed laser pod returned to storage")
	t.expect_eq(str(state.get_pilot("vega").get("assigned_fighter_id", "stale")), "", "Assigned pilot Vega detached on decommission")

	# Titan gunship 2-pod salvage check
	var titan: Dictionary = state.add_fighter_from_hull("titan_gunship", "base_hq", game_data)
	var tid: String = str(titan["id"])
	roster.install_fighter_upgrade(state, titan, "fighter_laser_pod")
	roster.install_fighter_upgrade(state, titan, "fighter_jammer_pod")
	t.expect_eq(int(roster.call("get_fighter_salvage_value", titan)), 210, "Titan-Aegis salvage value == 210 Cr (50% of 420)")
	var t_res: Dictionary = roster.call("decommission_fighter", state, tid) as Dictionary
	t.expect_true(bool(t_res.get("ok", false)), "Titan decommission succeeds")
	t.expect_eq(int(state.storage.get("fighter_laser_pod", 0)), 1, "Titan laser pod returned")
	t.expect_eq(int(state.storage.get("fighter_jammer_pod", 0)), 1, "Titan jammer pod returned")

	# Destroyed wreck removal: ok == true, 0 Cr refund
	var f2: Dictionary = state.get_fighter("fighter_2")
	f2["status"] = "destroyed"
	f2["hp"] = 0
	var cr_before_wreck: int = state.credits
	var wreck_res: Dictionary = roster.call("decommission_fighter", state, "fighter_2") as Dictionary
	t.expect_true(bool(wreck_res.get("ok", false)), "Clearing destroyed wreck succeeds")
	t.expect_eq(int(wreck_res.get("refund_credits", -1)), 0, "Destroyed wreck yields 0 Cr salvage")
	t.expect_eq(state.credits, cr_before_wreck, "Credits unchanged when clearing wreck")
	t.expect_true(state.get_fighter("fighter_2").is_empty(), "Destroyed wreck removed from state.fighters")


func _test_hangar_capacity_enforcement(t: TestContext, game_data: Node) -> void:
	var state := RunState.new()
	state.init_new_run("cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	t.expect_true(ops.has_method("get_hangar_capacity"), "BaseOpsManager exposes get_hangar_capacity()")
	t.expect_true(roster.has_method("decommission_fighter"), "RosterManager exposes decommission_fighter()")
	if not ops.has_method("get_hangar_capacity") or not roster.has_method("decommission_fighter"):
		return

	state.credits = 5000
	state.resources["steelite"] = 100
	state.resources["volt_cells"] = 100
	state.technicians = 4

	# Starting HQ has 3 fighters, fill to 6
	while state.fighters.size() < RunState.PILOTS_PER_HANGAR:
		state.add_fighter_from_hull("sky_dart_mk1", "base_hq", game_data)
	t.expect_eq(int(ops.call("get_hangar_capacity", state)), 6, "HQ hangar capacity == 6")

	var full_res: Dictionary = ops.start_manufacturing(state, "craft_sky_dart_mk1", 1, 1)
	t.expect_false(bool(full_res.get("ok", true)), "Cannot manufacture fighter when hangar is full (6/6)")
	t.expect_eq(str(full_res.get("reason_key", "")), "base.error.hangar_full", "Full hangar returns base.error.hangar_full")

	# Decommission 1 fighter -> 5/6
	roster.call("decommission_fighter", state, "fighter_1")
	var over_res: Dictionary = ops.start_manufacturing(state, "craft_sky_dart_mk1", 2, 1)
	t.expect_false(bool(over_res.get("ok", true)), "Cannot queue 2 fighters with only 1 open bay")
	t.expect_eq(str(over_res.get("reason_key", "")), "base.error.hangar_full", "Over-capacity queue returns base.error.hangar_full")

	var ok_res: Dictionary = ops.start_manufacturing(state, "craft_sky_dart_mk1", 1, 1)
	t.expect_true(bool(ok_res.get("ok", false)), "Can queue 1 fighter with 1 open bay")
	var dup_res: Dictionary = ops.start_manufacturing(state, "craft_sky_dart_mk1", 1, 1)
	t.expect_false(bool(dup_res.get("ok", true)), "Second queued fighter blocked while first occupies final bay")


func _test_interceptors_screen_decommission_ui(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var state := RunState.new()
	state.init_new_run("cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	var packed: PackedScene = ResourceLoader.load(INTERCEPTORS_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "interceptors_screen.tscn loads")
	if packed == null:
		return

	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	t.expect_true(screen.has_method("get_decommission_button"), "InterceptorsScreen exposes get_decommission_button()")
	if not screen.has_method("get_decommission_button"):
		tree.root.remove_child(screen)
		screen.free()
		return

	var btn: Button = screen.call("get_decommission_button") as Button
	t.expect_true(btn != null, "Decommission button exists for selected ready fighter")
	if btn != null:
		t.expect_false(btn.disabled, "Decommission button enabled for ready fighter")
		var cr_before: int = state.credits
		# First click arms confirmation
		btn.pressed.emit()
		t.expect_false(state.get_fighter("fighter_1").is_empty(), "First click confirms without deleting fighter_1")
		# Second click executes decommission
		var btn_confirm: Button = screen.call("get_decommission_button") as Button
		t.expect_true(btn_confirm != null, "Confirm button still present after first click")
		if btn_confirm != null:
			btn_confirm.pressed.emit()
		t.expect_true(state.get_fighter("fighter_1").is_empty(), "Second click removes fighter_1")
		t.expect_eq(state.credits, cr_before + 120, "Second click grants 120 Cr salvage")
		t.expect_ne(str(screen.call("get_selected_fighter_id")), "fighter_1", "Selected fighter updated away from removed fighter_1")

	# In-flight fighter disables decommission button
	var f2: Dictionary = state.get_fighter("fighter_2")
	f2["status"] = "intercepting"
	screen.call("refresh_all")
	var btn_flt: Button = screen.call("get_decommission_button") as Button
	t.expect_true(btn_flt != null and btn_flt.disabled, "Decommission button disabled when fighter is in flight")

	tree.root.remove_child(screen)
	screen.free()
