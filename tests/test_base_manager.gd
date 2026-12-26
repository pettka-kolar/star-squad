# res://tests/test_base_manager.gd
# Test-first unit & integration suite for Base Manager Screen (GDD v1.1):
# Facilities & Staff, Shared Research Lab, Shared Workshop, Roster & Hangar progression,
# veteran consumable gating, and Phase 3 dedicated management screen headless UI smoke checks.
extends RefCounted

const BASE_OPS_PATH: String = "res://scripts/base/base_ops_manager.gd"
const ROSTER_MGR_PATH: String = "res://scripts/base/roster_manager.gd"
const BLD_SCENE_PATH: String = "res://scenes/base/base_building_screen.tscn"
const RES_SCENE_PATH: String = "res://scenes/base/research_screen.tscn"
const MFG_SCENE_PATH: String = "res://scenes/base/manufacturing_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	var has_ops: bool = ResourceLoader.exists(BASE_OPS_PATH)
	var has_roster: bool = ResourceLoader.exists(ROSTER_MGR_PATH)
	var has_scene: bool = (
		ResourceLoader.exists(BLD_SCENE_PATH)
		and ResourceLoader.exists(RES_SCENE_PATH)
		and ResourceLoader.exists(MFG_SCENE_PATH)
	)
	t.expect_true(has_ops, "BaseOpsManager script exists at %s" % BASE_OPS_PATH)
	t.expect_true(has_roster, "RosterManager script exists at %s" % ROSTER_MGR_PATH)
	t.expect_true(has_scene, "Dedicated base management scenes exist (Building, Research, Manufacturing)")
	if not has_ops or not has_roster:
		return true

	var ops_script: Script = ResourceLoader.load(BASE_OPS_PATH) as Script
	var roster_script: Script = ResourceLoader.load(ROSTER_MGR_PATH) as Script
	t.expect_true(ops_script != null, "BaseOpsManager loads as Script")
	t.expect_true(roster_script != null, "RosterManager loads as Script")
	if ops_script == null or roster_script == null:
		return true

	_test_research_lab_and_staff(t, ops_script, game_data)
	_test_workshop_storage_and_refill(t, ops_script, roster_script, game_data)
	_test_roster_progression_and_equipment(t, roster_script, game_data)
	_test_training_gym_and_medbay_ticks(t, ops_script, roster_script, game_data)
	_test_veteran_persistence_and_consumable_gating(t, ops_script, roster_script, game_data)
	if has_scene:
		_test_base_manager_ui_smoke(t, ops_script, roster_script, game_data)
	return true


func _new_state(game_data: Node) -> RunState:
	var state := RunState.new()
	state.init_new_run("cadet", game_data)
	return state


func _has_tech_id(list: Array, tech_id: String) -> bool:
	for raw: Variant in list:
		if str((raw as Dictionary).get("id", "")) == tech_id:
			return true
	return false


func _find_seed_for_roll_le(target_prob: float) -> int:
	var rng := RandomNumberGenerator.new()
	for s: int in range(1, 5000):
		rng.seed = s
		if rng.randf() <= target_prob:
			return s
	return 1


func _test_research_lab_and_staff(t: TestContext, ops_script: Script, game_data: Node) -> void:
	var state: RunState = _new_state(game_data)
	var ops: Variant = ops_script.new(game_data)

	t.expect_eq(state.scientists, 5, "starts with 5 global Scientists")
	t.expect_eq(state.technicians, 5, "starts with 5 global Technicians")
	t.expect_true(int(ops.call("get_scientist_capacity", state)) >= 8, "base_hq research_lab provides >= 8 Scientist capacity")
	t.expect_true(int(ops.call("get_technician_capacity", state)) >= 8, "base_hq workshop provides >= 8 Technician capacity")

	var cr_before: int = state.credits
	var hire_sci: Dictionary = ops.call("hire_scientist", state) as Dictionary
	t.expect_true(bool(hire_sci.get("ok", false)), "hire_scientist succeeds within capacity")
	t.expect_eq(state.scientists, 6, "global Scientists increased to 6")
	t.expect_true(state.credits < cr_before, "hire_scientist deducts Credits")

	# Hidden tech gating: alien_linguistics hidden until alien_comm_badge obtained
	var vis_before: Array = ops.call("get_visible_technologies", state) as Array
	t.expect_false(_has_tech_id(vis_before, "alien_linguistics"), "alien_linguistics stays hidden before alien_comm_badge")

	state.obtained_alien_tech_ids.append("alien_comm_badge")
	var vis_after: Array = ops.call("get_visible_technologies", state) as Array
	t.expect_true(_has_tech_id(vis_after, "alien_linguistics"), "alien_linguistics appears once alien_comm_badge is obtained")

	# Parallel research & over-allocation rejection
	var r1: Dictionary = ops.call("start_or_update_research", state, "terran_field_gadgets", 3) as Dictionary
	var r2: Dictionary = ops.call("start_or_update_research", state, "alien_linguistics", 3) as Dictionary
	var r_over: Dictionary = ops.call("start_or_update_research", state, "volt_weaponry", 1) as Dictionary
	t.expect_true(bool(r1.get("ok", false)), "starts parallel project #1 with 3 Scientists")
	t.expect_true(bool(r2.get("ok", false)), "starts parallel project #2 with 3 Scientists")
	t.expect_false(bool(r_over.get("ok", true)), "rejects over-allocating beyond total Scientists")
	t.expect_eq(int(ops.call("get_idle_scientists", state)), 0, "idle Scientists drops to 0 when 6/6 allocated")

	# Seeded deterministic breakthrough for alien_linguistics
	var info: Dictionary = ops.call("get_research_breakthrough_info", state, "alien_linguistics") as Dictionary
	t.expect_has_key(info, "label", "breakthrough info includes friendly qualitative label")
	t.expect_true(float(info.get("chance", 0.0)) > 0.0, "alien_linguistics breakthrough chance > 0")

	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# Set hours_spent high enough to guarantee deterministic breakthrough
	(state.get("active_research") as Dictionary)["alien_linguistics"]["hours_spent"] = 1000.0
	var evs: Array = ops.call("tick_research_hour", state, rng) as Array
	var completed_ling: bool = false
	for raw_ev: Variant in evs:
		var ev: Dictionary = raw_ev as Dictionary
		if str(ev.get("type", "")) == "research_completed" and str(ev.get("tech_id", "")) == "alien_linguistics":
			completed_ling = true
			t.expect_true(bool(ev.get("auto_pause", false)), "research_completed requests auto_pause")
	t.expect_true(completed_ling, "tick_research_hour completes alien_linguistics")
	t.expect_true(state.researched_tech_ids.has("alien_linguistics"), "alien_linguistics added to researched_tech_ids")
	t.expect_true(bool(state.revealed_meters.get("diplomatic_trust", false)), "reveal_diplomatic_trust_meter flips diplomatic_trust visible")
	t.expect_eq(int(ops.call("get_idle_scientists", state)), 3, "completed research frees its 3 allocated Scientists")

	# base_build_cost_minus_10_pct global effect check
	state.obtained_alien_tech_ids.append("alien_shield_emitter")
	var base_cost: Dictionary = ops.call("get_facility_cost", state, "medbay") as Dictionary
	ops.call("start_or_update_research", state, "alien_materials_analysis", 3)
	(state.get("active_research") as Dictionary)["alien_materials_analysis"]["hours_spent"] = 1000.0
	ops.call("tick_research_hour", state, rng)
	var disc_cost: Dictionary = ops.call("get_facility_cost", state, "medbay") as Dictionary
	t.expect_true(state.researched_tech_ids.has("alien_materials_analysis"), "alien_materials_analysis researched")
	t.expect_true(int(disc_cost.get("credits", 0)) < int(base_cost.get("credits", 0)), "base_build_cost_minus_10_pct discounts facility Credit cost")


func _test_workshop_storage_and_refill(t: TestContext, ops_script: Script, roster_script: Script, game_data: Node) -> void:
	var state: RunState = _new_state(game_data)
	var ops: Variant = ops_script.new(game_data)
	var roster: Variant = roster_script.new(game_data)

	# Reject unresearched manufacturable
	var blocked: Dictionary = ops.call("start_manufacturing", state, "volt_carbine", 1, 2) as Dictionary
	t.expect_false(bool(blocked.get("ok", true)), "rejects manufacturing volt_carbine before volt_weaponry is researched")

	# Unlock terran_field_gadgets -> flash_dash_pack (cost: 75 Cr, 2 steelite, 3 volt_cells; batch 3; work_hours 10)
	state.researched_tech_ids.append("terran_field_gadgets")
	state.credits = 500
	state.resources["steelite"] = 10
	state.resources["volt_cells"] = 10
	var stock_before: int = int(state.storage.get("flash_dash_pack", 0))

	var order_res: Dictionary = ops.call("start_manufacturing", state, "flash_dash_pack", 2, 4) as Dictionary
	t.expect_true(bool(order_res.get("ok", false)), "starts manufacturing 2 batches of flash_dash_pack with 4 techs")
	t.expect_eq(state.credits, 350, "deducts upfront Credits (2 * 75 = 150)")
	t.expect_eq(int(state.resources["steelite"]), 6, "deducts upfront Steelite (2 * 2 = 4)")
	t.expect_eq(int(state.resources["volt_cells"]), 4, "deducts upfront Volt-Cells (2 * 3 = 6)")

	var order_id: String = str(order_res.get("order_id", ""))
	# 4 techs * 2.5 hrs = 10 progress hrs -> completes 1st batch (+3)
	var evs1: Array = ops.call("tick_manufacturing", state, 2.5) as Array
	t.expect_eq(int(state.storage.get("flash_dash_pack", 0)), stock_before + 3, "delivers batch_quantity (3) into global storage")
	t.expect_true(evs1.size() >= 1 and str((evs1[0] as Dictionary).get("type", "")) == "manufacturing_completed", "emits manufacturing_completed event")

	# Cancel remaining 1 unbuilt unit -> refunds 75 Cr, 2 steelite, 3 volt_cells & frees technicians
	var cancel_res: Dictionary = ops.call("cancel_manufacturing", state, order_id) as Dictionary
	t.expect_true(bool(cancel_res.get("ok", false)), "cancel_manufacturing succeeds for remaining unit")
	t.expect_eq(state.credits, 425, "cancel refunds remaining unbuilt Credits (+75)")
	t.expect_eq(int(state.resources["steelite"]), 8, "cancel refunds remaining unbuilt Steelite (+2)")
	t.expect_eq(int(state.resources["volt_cells"]), 7, "cancel refunds remaining unbuilt Volt-Cells (+3)")
	t.expect_eq(int(ops.call("get_idle_technicians", state)), state.technicians, "cancel frees all allocated Technicians")

	# Consumable auto-refill pulls up to 3 charges from storage and warns when dry
	state.storage["flash_dash_pack"] = 2
	var nova: Dictionary = state.get_soldier("nova")
	var warnings: Array = roster.call("refill_squad_consumables", state, [nova]) as Array
	var charges: Dictionary = nova.get("mission_charges", {}) as Dictionary
	t.expect_eq(int(charges.get("flash_dash", -1)), 2, "auto-refill pulls remaining 2 flash_dash_pack charges")
	t.expect_eq(int(state.storage.get("flash_dash_pack", -1)), 0, "global storage decremented to 0 after refill")
	t.expect_true(warnings.size() >= 1, "refill_squad_consumables emits low-stock warning when storage runs dry")


func _test_roster_progression_and_equipment(t: TestContext, roster_script: Script, game_data: Node) -> void:
	var state: RunState = _new_state(game_data)
	var roster: Variant = roster_script.new(game_data)

	# Non-linear attribute cost formula: roundi(20 * pow(level, 1.4))
	t.expect_eq(int(roster.call("get_attribute_upgrade_cost", 10)), roundi(20.0 * pow(10.0, 1.4)), "attribute upgrade cost matches 20 * level^1.4 at level 10")

	var rex: Dictionary = state.get_soldier("rex")
	rex["xp"] = 1000
	var max_hp_before: int = int(rex["max_hp"])
	var upg_res: Dictionary = roster.call("upgrade_soldier_attribute", rex, "brawn") as Dictionary
	t.expect_true(bool(upg_res.get("ok", false)), "upgrade_soldier_attribute succeeds for Rex brawn")
	t.expect_eq(int((rex["attributes"] as Dictionary)["brawn"]), 11, "Rex brawn increased 10 -> 11")
	t.expect_true(int(rex["max_hp"]) > max_hp_before, "upgrading brawn scales max_hp upward")

	# Cap at 24
	(rex["attributes"] as Dictionary)["brawn"] = 24
	var cap_res: Dictionary = roster.call("upgrade_soldier_attribute", rex, "brawn") as Dictionary
	t.expect_false(bool(cap_res.get("ok", true)), "attribute upgrade enforces cap at 24")

	# Pilot upgrade
	var vega: Dictionary = state.get_pilot("vega")
	vega["xp"] = 1000
	var p_upg: Dictionary = roster.call("upgrade_pilot_attribute", vega, "gunnery") as Dictionary
	t.expect_true(bool(p_upg.get("ok", false)), "upgrade_pilot_attribute succeeds for Vega gunnery")
	t.expect_eq(int((vega["attributes"] as Dictionary)["gunnery"]), 11, "Vega gunnery increased 10 -> 11")

	# Skill learning & 4-slot loadout cap
	rex["xp"] = 500
	var can_fail: Dictionary = roster.call("can_learn_skill", rex, "master_override") as Dictionary
	t.expect_false(bool(can_fail.get("ok", true)), "rejects learning skill when attribute requirements not met")

	var learn_ok: Dictionary = roster.call("learn_skill", rex, "heavy_sweep") as Dictionary
	if bool(learn_ok.get("ok", false)):
		t.expect_true((rex["unlocked_skills"] as Array).has("heavy_sweep"), "learned skill added to unlocked_skills")
		var equip_over: Dictionary = roster.call("equip_skill", rex, "heavy_sweep") as Dictionary
		t.expect_false(bool(equip_over.get("ok", true)), "enforces max 4 equipped skills cap")
	else:
		# Fallback if heavy_sweep isn't eligible on Rex: test equip cap directly
		t.expect_eq((rex["equipped_skills"] as Array).size(), 4, "Rex starts with 4 equipped skills (at cap)")

	# Veteran consumable gating statuses
	var status_basic: Dictionary = roster.call("get_equipped_skill_status", state, rex, "power_breach") as Dictionary
	t.expect_eq(str(status_basic.get("status", "")), "ready", "non-consumable skill is always 'ready'")

	var status_locked: Dictionary = roster.call("get_equipped_skill_status", state, rex, "plasma_grenade") as Dictionary
	t.expect_eq(str(status_locked.get("status", "")), "locked_needs_research", "plasma_grenade flags 'locked_needs_research' before plasma_containment")

	state.researched_tech_ids.append("plasma_containment")
	state.storage["plasma_grenade_pack"] = 0
	var status_oos: Dictionary = roster.call("get_equipped_skill_status", state, rex, "plasma_grenade") as Dictionary
	t.expect_eq(str(status_oos.get("status", "")), "out_of_stock", "plasma_grenade flags 'out_of_stock' when researched with 0 stock")

	state.storage["plasma_grenade_pack"] = 3
	var status_ready: Dictionary = roster.call("get_equipped_skill_status", state, rex, "plasma_grenade") as Dictionary
	t.expect_eq(str(status_ready.get("status", "")), "ready", "plasma_grenade flags 'ready' when researched and stocked")

	# Weapon / Armor swap with global storage & Fighter upgrades
	var pip: Dictionary = state.get_soldier("pip")
	var wc_before: int = int(state.storage.get("volt_carbine", 0))
	var eq_w: Dictionary = roster.call("equip_soldier_weapon", state, pip, "volt_carbine") as Dictionary
	t.expect_true(bool(eq_w.get("ok", false)), "equips volt_carbine from global storage onto Pip")
	t.expect_eq(int(state.storage.get("volt_carbine", 0)), wc_before - 1, "global storage decrements volt_carbine")

	var pip_hp_before: int = int(pip["max_hp"])
	var eq_a: Dictionary = roster.call("equip_soldier_armor", state, pip, "xeno_vest") as Dictionary
	t.expect_true(bool(eq_a.get("ok", false)), "equips xeno_vest from global storage onto Pip")
	t.expect_eq(int(pip["max_hp"]), pip_hp_before + 4, "xeno_vest grants +4 max_hp_bonus")

	var un_a: Dictionary = roster.call("equip_soldier_armor", state, pip, "") as Dictionary
	t.expect_true(bool(un_a.get("ok", false)), "unequipping armor returns it to global storage")
	t.expect_eq(int(pip["max_hp"]), pip_hp_before, "unequipping xeno_vest removes +4 max_hp_bonus")

	state.storage["fighter_laser_pod"] = 1
	var fighter: Dictionary = state.get_fighter("fighter_1")
	var inst: Dictionary = roster.call("install_fighter_upgrade", state, fighter, "fighter_laser_pod") as Dictionary
	t.expect_true(bool(inst.get("ok", false)), "installs fighter_laser_pod from global storage")
	t.expect_true((fighter["upgrades"] as Array).has("fighter_laser_pod"), "fighter now has fighter_laser_pod installed")
	var rem: Dictionary = roster.call("remove_fighter_upgrade", state, fighter, "fighter_laser_pod") as Dictionary
	t.expect_true(bool(rem.get("ok", false)), "removes fighter_laser_pod back to global storage")
	t.expect_eq(int(state.storage.get("fighter_laser_pod", 0)), 1, "fighter_laser_pod returned to global storage")


func _test_training_gym_and_medbay_ticks(t: TestContext, _ops_script: Script, roster_script: Script, game_data: Node) -> void:
	var state: RunState = _new_state(game_data)
	var roster: Variant = roster_script.new(game_data)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var sim := GeoscapeSim.new(state, game_data, rng)
	sim.auto_spawning_enabled = false

	var hq: Dictionary = state.get_base("base_hq")
	(hq["facilities"] as Array).append("training_gym")
	(hq["facilities"] as Array).append("medbay")

	var rex: Dictionary = state.get_soldier("rex")
	var nova: Dictionary = state.get_soldier("nova")
	var vega: Dictionary = state.get_pilot("vega")
	nova["hp"] = 3
	nova["max_hp"] = 10

	var rex_xp_before: int = int(rex["xp"])
	var vega_xp_before: int = int(vega["xp"])
	roster.call("set_soldier_assignment", state, rex, "training_gym")
	roster.call("set_pilot_assignment", state, vega, "training_gym")
	roster.call("set_soldier_assignment", state, nova, "medbay")

	sim.advance_hours(5.0)
	t.expect_true(int(rex["xp"]) > rex_xp_before, "soldier assigned to training_gym gains passive XP")
	t.expect_true(int(vega["xp"]) > vega_xp_before, "pilot assigned to training_gym gains passive XP")
	t.expect_true(int(nova["hp"]) >= 8, "wounded soldier assigned to medbay heals rapidly over 5h")


func _test_veteran_persistence_and_consumable_gating(t: TestContext, _ops_script: Script, roster_script: Script, game_data: Node) -> void:
	var state: RunState = _new_state(game_data)
	var roster: Variant = roster_script.new(game_data)

	var rex: Dictionary = state.get_soldier("rex")
	var vega: Dictionary = state.get_pilot("vega")
	rex["xp"] = 800
	vega["xp"] = 800
	roster.call("upgrade_soldier_attribute", rex, "brawn")
	roster.call("upgrade_pilot_attribute", vega, "gunnery")
	state.researched_tech_ids.append("plasma_containment")
	state.storage["plasma_grenade_pack"] = 6

	state.start_new_run_with_veterans("commander", game_data)
	var rex_new: Dictionary = state.get_soldier("rex")
	var vega_new: Dictionary = state.get_pilot("vega")
	t.expect_eq(int((rex_new["attributes"] as Dictionary)["brawn"]), 11, "Rex keeps upgraded brawn across runs")
	t.expect_eq(int((vega_new["attributes"] as Dictionary)["gunnery"]), 11, "Vega keeps upgraded gunnery across runs")
	t.expect_true(state.researched_tech_ids.is_empty(), "researched_tech_ids resets on new run")

	var gate_info: Dictionary = roster.call("get_equipped_skill_status", state, rex_new, "plasma_grenade") as Dictionary
	t.expect_eq(str(gate_info.get("status", "")), "locked_needs_research", "carried-over plasma_grenade cleanly gates until re-researched")


func _test_base_manager_ui_smoke(t: TestContext, ops_script: Script, roster_script: Script, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "en"

	var state: RunState = _new_state(game_data)
	var ops: Variant = ops_script.new(game_data)
	var roster: Variant = roster_script.new(game_data)

	for pair: Array in [
		["BaseBuildingScreen", BLD_SCENE_PATH],
		["ResearchScreen", RES_SCENE_PATH],
		["ManufacturingScreen", MFG_SCENE_PATH],
	]:
		var s_name: String = str(pair[0])
		var packed: PackedScene = ResourceLoader.load(str(pair[1])) as PackedScene
		var screen: Node = packed.instantiate()
		tree.root.add_child(screen)
		if screen.has_method("setup_screen"):
			screen.call("setup_screen", state, ops, roster, "base_hq")

		if loc != null:
			loc.call("set_locale", "default")
			var h_def: String = str(screen.call("get_header_title_text")) if screen.has_method("get_header_title_text") else ""
			loc.call("set_locale", "en")
			var h_en: String = str(screen.call("get_header_title_text")) if screen.has_method("get_header_title_text") else ""
			loc.call("set_locale", "cs")
			var h_cs: String = str(screen.call("get_header_title_text")) if screen.has_method("get_header_title_text") else ""
			t.expect_true(not h_def.is_empty(), "%s header non-empty in 'default'" % s_name)
			t.expect_true(not h_en.is_empty(), "%s header non-empty in 'en'" % s_name)
			t.expect_true(not h_cs.is_empty(), "%s header non-empty in 'cs'" % s_name)
			t.expect_ne(h_cs, h_en, "%s header localizes between 'en' and 'cs'" % s_name)

		tree.root.remove_child(screen)
		screen.free()

	if loc != null:
		loc.call("set_locale", prev_loc)
