# res://tests/test_content_depth_pass3.gd
# Test-first QA suite for Pass 3 Content Depth, Special Missions & Multi-Slot Saves:
#   - 2nd Assault Advanced skill (seismic_slam) & 3 new Tier 2-3 challenges
#   - Cryo prominent_tag expansion (>= 4 challenges)
#   - Distinct peace_summit weighting & multi-objective mothership_finale (2 Shield Pylons)
#   - Data-driven finale unlock checks via active_global_effects
#   - Multi-slot SaveManager (Slots 1-3) + NewRunScreen slot bar smoke
extends RefCounted

const SLOT_TEST_DIR: String = "user://qa_pass3_slots"


func run(t: TestContext, game_data: Node) -> bool:
	_cleanup_slot_dir()
	_test_skills_challenges_and_cryo(t, game_data)
	_test_special_grids_and_mothership_lock(t, game_data)
	_test_data_driven_finale_unlocks(t, game_data)
	_test_multi_slot_saves_and_ui(t, game_data)
	_cleanup_slot_dir()
	return true


func _test_skills_challenges_and_cryo(t: TestContext, game_data: Node) -> void:
	var sk: Dictionary = game_data.call("get_skill", "seismic_slam") as Dictionary
	t.expect_false(sk.is_empty(), "seismic_slam exists in GameData")
	if not sk.is_empty():
		t.expect_eq(str(sk.get("role_affinity", "")), "assault", "seismic_slam role_affinity == 'assault'")
		t.expect_eq(str(sk.get("skill_tier", "")), "advanced", "seismic_slam skill_tier == 'advanced'")
		t.expect_eq(int(sk.get("cooldown", 0)), 3, "seismic_slam cooldown == 3")
		t.expect_eq(int(sk.get("skill_bonus", 0)), 20, "seismic_slam skill_bonus == 20")
		t.expect_true(AssetLibrary.get_skill_icon("seismic_slam") != null, "seismic_slam resolves non-null icon")

	var assault_adv_count: int = 0
	var s_map: Dictionary = game_data.get("skills_by_id") as Dictionary
	for raw_sid: Variant in s_map:
		var sdef: Dictionary = s_map[raw_sid] as Dictionary
		if str(sdef.get("role_affinity", "")) == "assault" and str(sdef.get("skill_tier", "")) == "advanced":
			assault_adv_count += 1
	t.expect_eq(assault_adv_count, 2, "Assault has 2 Advanced skills matching other roles")

	var expected_ch: Dictionary = {
		"sealed_plasma_crate": ["loot_cache", 2],
		"plasma_geyser_rift": ["open_terrain", 3],
		"overmind_shield_pylon": ["alien_tech", 3],
	}
	for cid: String in expected_ch:
		var ch: Dictionary = game_data.call("get_challenge", cid) as Dictionary
		t.expect_false(ch.is_empty(), "Challenge '%s' exists" % cid)
		if not ch.is_empty():
			var spec: Array = expected_ch[cid] as Array
			t.expect_eq(str(ch.get("tile_type", "")), str(spec[0]), "'%s' tile_type == '%s'" % [cid, str(spec[0])])
			t.expect_eq(int(ch.get("tier", 0)), int(spec[1]), "'%s' tier == %d" % [cid, int(spec[1])])

	var cryo_count: int = 0
	var c_map: Dictionary = game_data.get("challenges_by_id") as Dictionary
	for raw_cid: Variant in c_map:
		var ch: Dictionary = c_map[raw_cid] as Dictionary
		if (ch.get("prominent_tags", []) as Array).has("cryo"):
			cryo_count += 1
	t.expect_true(cryo_count >= 4, "cryo appears in prominent_tags of >= 4 challenges (got %d)" % cryo_count)


func _test_special_grids_and_mothership_lock(t: TestContext, game_data: Node) -> void:
	# 1. peace_summit weights contact_zone + alien_tech well above alien_guard
	var peace_diplo: int = 0
	var peace_guard: int = 0
	for seed_v: int in range(1, 16):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_v * 101
		var gen := MissionGridGenerator.new(game_data, rng)
		var g: Dictionary = gen.generate_mission_grid("peace_summit", 3, 7, 7)
		var tiles: Dictionary = g.get("tiles", {}) as Dictionary
		for cv: Variant in tiles:
			var tt: String = str((tiles[cv] as Dictionary).get("tile_type", ""))
			if tt == "contact_zone" or tt == "alien_tech":
				peace_diplo += 1
			elif tt == "alien_guard":
				peace_guard += 1
	t.expect_true(peace_diplo > peace_guard * 2, "peace_summit favors contact_zone/alien_tech (%d) over alien_guard (%d)" % [peace_diplo, peace_guard])

	# 2. mothership_finale spawns 2 overmind_shield_pylon sub-objectives
	var ms_rng := RandomNumberGenerator.new()
	ms_rng.seed = 2026
	var ms_gen := MissionGridGenerator.new(game_data, ms_rng)
	var ms_grid: Dictionary = ms_gen.generate_mission_grid("mothership_finale", 4, 8, 8)
	var subs: Array = ms_grid.get("sub_objective_coords", []) as Array
	t.expect_eq(subs.size(), 2, "mothership_finale has 2 sub_objective_coords")
	if subs.size() == 2:
		var c0: Vector2i = subs[0] as Vector2i
		var c1: Vector2i = subs[1] as Vector2i
		t.expect_ne(c0, c1, "Sub-objective coordinates are distinct")
		var tiles_ms: Dictionary = ms_grid.get("tiles", {}) as Dictionary
		for sc: Vector2i in [c0, c1]:
			var td: Dictionary = tiles_ms[sc] as Dictionary
			t.expect_true(bool(td.get("is_sub_objective", false)), "Sub-objective tile flagged is_sub_objective")
			t.expect_eq(str((td.get("challenge", {}) as Dictionary).get("id", "")), "overmind_shield_pylon", "Sub-objective uses overmind_shield_pylon")

	# 3. MissionScreen enforces lock until both pylons cleared
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or subs.size() != 2:
		return
	var packed: PackedScene = ResourceLoader.load("res://scenes/mission/mission_screen.tscn") as PackedScene
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var squad: Array[Dictionary] = []
	for s: Dictionary in state.soldiers:
		if squad.size() < 3:
			squad.append(s)
	var site: Dictionary = {"id": "ms_test", "mission_type": "mothership_finale", "difficulty_tier": "cadet", "max_tier": 4, "grid_size": 8}
	screen.call("start_mission", state, site, squad)

	t.expect_true(screen.has_method("is_objective_locked"), "MissionScreen exposes is_objective_locked()")
	t.expect_true(screen.has_method("get_remaining_sub_objectives"), "MissionScreen exposes get_remaining_sub_objectives()")
	if screen.has_method("is_objective_locked"):
		t.expect_true(bool(screen.call("is_objective_locked")), "Mothership objective starts locked")
		t.expect_eq(int(screen.call("get_remaining_sub_objectives")), 2, "2 shield pylons remaining at start")
		var live_grid: Dictionary = screen.get("_mission_grid") as Dictionary
		var live_subs: Array = live_grid.get("sub_objective_coords", []) as Array
		var obj_c: Vector2i = live_grid["objective_coords"] as Vector2i
		screen.set("_selected_tile_coords", obj_c)
		screen.call("_on_soldier_skill_pressed", 0, "power_breach")
		t.expect_false(bool((live_grid["tiles"][obj_c] as Dictionary).get("cleared", false)), "Locked objective cannot be cleared")
		for sc_v: Variant in live_subs:
			var sc: Vector2i = sc_v as Vector2i
			(live_grid["tiles"][sc] as Dictionary)["cleared"] = true
		t.expect_false(bool(screen.call("is_objective_locked")), "Clearing both shield pylons unlocks objective")
		t.expect_eq(int(screen.call("get_remaining_sub_objectives")), 0, "0 shield pylons remaining")

	tree.root.remove_child(screen)
	screen.free()


func _test_data_driven_finale_unlocks(t: TestContext, game_data: Node) -> void:
	var ops := BaseOpsManager.new(game_data)

	# Military finale via global_effect without hardcoded tech ID
	var s1: RunState = RunState.create_new_run({}, "cadet", game_data)
	s1.active_global_effects = ["unlock_military_finale"]
	s1.built_special_craft = ["star_breacher_shuttle"]
	var ev1: Array[Dictionary] = []
	ops.check_special_mission_unlocks(s1, ev1)
	var has_ms: bool = false
	for ms: Dictionary in s1.mission_sites:
		if str(ms.get("mission_type", "")) == "mothership_finale":
			has_ms = true
	t.expect_true(has_ms, "unlock_military_finale global effect unlocks mothership_finale")

	# Peace Summit via global_effect without hardcoded tech ID
	var s2: RunState = RunState.create_new_run({}, "cadet", game_data)
	s2.active_global_effects = ["unlock_peace_summit_when_trust_80"]
	s2.diplomatic_trust = s2.get_diplomatic_trust_target(game_data)
	var ev2: Array[Dictionary] = []
	ops.check_special_mission_unlocks(s2, ev2)
	var has_ps: bool = false
	for ps: Dictionary in s2.mission_sites:
		if str(ps.get("mission_type", "")) == "peace_summit":
			has_ps = true
	t.expect_true(has_ps, "unlock_peace_summit_when_trust_80 global effect unlocks peace_summit")


func _test_multi_slot_saves_and_ui(t: TestContext, game_data: Node) -> void:
	var sm := SaveManager.new(SLOT_TEST_DIR)
	t.expect_eq(SaveManager.MAX_SAVE_SLOTS, 3, "SaveManager.MAX_SAVE_SLOTS == 3")
	t.expect_true(sm.has_method("get_all_slot_previews"), "SaveManager exposes get_all_slot_previews()")
	if not sm.has_method("get_all_slot_previews"):
		return

	var r1: RunState = RunState.create_new_run({}, "cadet", game_data)
	r1.credits = 1111
	var r2: RunState = RunState.create_new_run({}, "commander", game_data)
	r2.credits = 2222
	var r3: RunState = RunState.create_new_run({}, "hero", game_data)
	r3.credits = 3333

	t.expect_true(bool(sm.call("save_slot", 1, r1)), "save_slot(1) succeeds")
	t.expect_true(bool(sm.call("save_slot", 2, r2)), "save_slot(2) succeeds")
	t.expect_true(bool(sm.call("save_slot", 3, r3)), "save_slot(3) succeeds")

	var previews: Array = sm.call("get_all_slot_previews") as Array
	t.expect_eq(previews.size(), 3, "get_all_slot_previews returns 3 slots")
	if previews.size() == 3:
		t.expect_eq(int((previews[0] as Dictionary).get("credits", 0)), 1111, "Slot 1 credits == 1111")
		t.expect_eq(int((previews[1] as Dictionary).get("credits", 0)), 2222, "Slot 2 credits == 2222")
		t.expect_eq(int((previews[2] as Dictionary).get("credits", 0)), 3333, "Slot 3 credits == 3333")

	sm.call("delete_slot", 2)
	t.expect_true(bool(sm.call("has_slot", 1)), "Slot 1 intact after deleting Slot 2")
	t.expect_false(bool(sm.call("has_slot", 2)), "Slot 2 deleted")
	t.expect_true(bool(sm.call("has_slot", 3)), "Slot 3 intact after deleting Slot 2")

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"
	var packed: PackedScene = ResourceLoader.load("res://scenes/ui/new_run_screen.tscn") as PackedScene
	if packed != null:
		var menu: Control = packed.instantiate() as Control
		tree.root.add_child(menu)
		var got_slots: Array[int] = []
		if menu.has_signal("save_slot_selected"):
			menu.connect("save_slot_selected", func(s: int) -> void: got_slots.append(s))
		for lc: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", lc)
			menu.call("setup_screen", SaveManager.create_default_profile(), sm.get_active_run_preview(), sm.call("get_all_slot_previews"), 1)
		t.expect_true(menu.has_signal("save_slot_selected"), "NewRunScreen exposes save_slot_selected signal")
		tree.root.remove_child(menu)
		menu.free()
	if loc != null:
		loc.call("set_locale", prev_loc)


func _cleanup_slot_dir() -> void:
	var dir := DirAccess.open(SLOT_TEST_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var fn: String = dir.get_next()
	while not fn.is_empty():
		if not dir.current_is_dir():
			dir.remove(fn)
		fn = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SLOT_TEST_DIR))
