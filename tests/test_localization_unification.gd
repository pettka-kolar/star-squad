# res://tests/test_localization_unification.gd
# Test-first QA suite verifying vocabulary unification, tag/scaling coverage,
# and zero raw code tokens or untranslated English leaks across EN & CS tooltips.
extends RefCounted

const PILOT_COUNTER_TAGS: Array[String] = [
	"rapid_fire",
	"evasive_lock",
	"precision_strike",
	"heavy_burst",
	"counter_jam",
	"emp_disable",
]

const SCALING_MODES: Array[String] = [
	"primary_only",
	"average_pair",
	"highest_of_pair",
]


func run(t: TestContext, game_data: Node) -> bool:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	var loc: Node = tree.root.get_node_or_null("Loc")
	t.expect_true(loc != null, "Loc autoload available")
	if loc == null:
		return true
	var prev_loc: String = str(loc.call("get_locale"))

	_test_tag_and_scaling_keys(t, game_data, loc)
	_test_code_leak_free_formulas(t, loc)
	_test_soldiers_skill_tooltip_cs(t, game_data, loc, tree)
	_test_mission_tooltips_cs(t, game_data, loc, tree)
	_test_interception_modal_cs(t, game_data, loc, tree)
	_test_situation_comic_modal_cs(t, loc, tree)
	_test_encyclopedia_builder_cs(t, game_data, loc)
	_test_cs_canonical_vocabulary(t, game_data, loc)

	loc.call("set_locale", prev_loc)
	return true


func _test_tag_and_scaling_keys(t: TestContext, game_data: Node, loc: Node) -> void:
	var mission_tags: Dictionary = {}
	var s_map: Dictionary = game_data.get("skills_by_id") as Dictionary
	for raw_sid: Variant in s_map:
		var sk: Dictionary = s_map[raw_sid] as Dictionary
		for tg: Variant in sk.get("action_tags", []):
			mission_tags[str(tg)] = true
		for tg: Variant in sk.get("counter_tags", []):
			mission_tags[str(tg)] = true
	var c_map: Dictionary = game_data.get("challenges_by_id") as Dictionary
	for raw_cid: Variant in c_map:
		var ch: Dictionary = c_map[raw_cid] as Dictionary
		for tg: Variant in ch.get("prominent_tags", []):
			mission_tags[str(tg)] = true
		for raw_a: Variant in ch.get("approaches", []):
			for tg: Variant in (raw_a as Dictionary).get("tags", []):
				mission_tags[str(tg)] = true

	var pilot_tags: Dictionary = {}
	for ptag: String in PILOT_COUNTER_TAGS:
		pilot_tags[ptag] = true
	if game_data.has_method("get_all_pilot_skills"):
		for psk: Dictionary in game_data.call("get_all_pilot_skills"):
			for tg: Variant in psk.get("counter_tags", []):
				pilot_tags[str(tg)] = true
	if game_data.has_method("get_all_ufo_classes"):
		for ucls: Dictionary in game_data.call("get_all_ufo_classes"):
			for tg: Variant in ucls.get("prominent_tags", []):
				pilot_tags[str(tg)] = true

	for loc_code: String in ["en", "cs"]:
		loc.call("set_locale", loc_code)
		for tag: Variant in mission_tags.keys():
			var key: String = "term.tag." + str(tag)
			var val: String = str(loc.call("t", key, {}, "action_tag"))
			t.expect_ne(val, key, "Mission tag '%s' localized in '%s'" % [tag, loc_code])
			t.expect_false(val.is_empty(), "Mission tag '%s' non-empty in '%s'" % [tag, loc_code])

		for ptag: Variant in pilot_tags.keys():
			var pkey: String = "term.pilot_tag." + str(ptag)
			var pval: String = str(loc.call("t", pkey, {}, "pilot_tag"))
			t.expect_ne(pval, pkey, "Pilot tag '%s' localized in '%s'" % [ptag, loc_code])
			t.expect_false(pval.contains("_"), "Pilot tag '%s' has no underscore in '%s' ('%s')" % [ptag, loc_code, pval])

		for mode: String in SCALING_MODES:
			var skey: String = "skill.scaling." + mode
			var sval: String = str(loc.call("t", skey))
			t.expect_ne(sval, skey, "Scaling mode '%s' localized in '%s'" % [mode, loc_code])
			t.expect_false(sval.contains("_"), "Scaling mode '%s' has no underscore in '%s' ('%s')" % [mode, loc_code, sval])


func _test_code_leak_free_formulas(t: TestContext, loc: Node) -> void:
	for loc_code: String in ["en", "cs"]:
		loc.call("set_locale", loc_code)
		var ac_det: String = str(loc.call("t", "tooltip.alien_control.details", {
			"pct": 30,
			"factor": "0.75",
			"gross": 200,
			"upkeep": 50,
			"net": 150,
		}))
		t.expect_false(ac_det.contains("clamp("), "tooltip.alien_control.details has no clamp() in '%s'" % loc_code)
		if loc_code == "en":
			t.expect_false(ac_det.contains(" cr"), "tooltip.alien_control.details uses 'Cr' not 'cr' in 'en'")
		else:
			t.expect_false(ac_det.contains(" kr\n") or ac_det.ends_with(" kr"), "tooltip.alien_control.details uses 'kr.' in 'cs'")

		var mfg_det: String = str(loc.call("t", "mfg.tooltip.speed_details"))
		t.expect_false(mfg_det.contains("work_hours"), "mfg.tooltip.speed_details has no 'work_hours' in '%s'" % loc_code)
		t.expect_false(mfg_det.contains("pracovní_hodiny"), "mfg.tooltip.speed_details has no 'pracovní_hodiny' in '%s'" % loc_code)


func _test_soldiers_skill_tooltip_cs(t: TestContext, game_data: Node, loc: Node, tree: SceneTree) -> void:
	var packed: PackedScene = ResourceLoader.load("res://scenes/base/soldiers_screen.tscn") as PackedScene
	t.expect_true(packed != null, "soldiers_screen.tscn loads")
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	loc.call("set_locale", "cs")
	for sid: String in ["power_breach", "blitz_rush", "cryo_slam"]:
		var sk: Dictionary = game_data.call("get_skill", sid) as Dictionary
		if sk.is_empty():
			continue
		var tip: Dictionary = screen.call("_build_skill_def_tooltip", sid, sk) as Dictionary
		var det: String = str(tip.get("details", ""))
		t.expect_false(det.contains("primary_only"), "Soldiers tooltip '%s' hides primary_only in cs" % sid)
		t.expect_false(det.contains("average_pair"), "Soldiers tooltip '%s' hides average_pair in cs" % sid)
		t.expect_false(det.contains("highest_of_pair"), "Soldiers tooltip '%s' hides highest_of_pair in cs" % sid)
		t.expect_false(det.contains("Tagy:"), "Soldiers tooltip '%s' uses Štítky not Tagy in cs" % sid)
		t.expect_false(det.contains("schopnost"), "Soldiers tooltip '%s' uses dovednost not schopnost in cs" % sid)
		t.expect_false(det.contains("term.tag."), "Soldiers tooltip '%s' has no raw term.tag. in cs" % sid)

	tree.root.remove_child(screen)
	screen.free()


func _test_mission_tooltips_cs(t: TestContext, game_data: Node, loc: Node, tree: SceneTree) -> void:
	var packed: PackedScene = ResourceLoader.load("res://scenes/mission/mission_screen.tscn") as PackedScene
	t.expect_true(packed != null, "mission_screen.tscn loads")
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var squad: Array[Dictionary] = []
	for s: Dictionary in state.soldiers:
		if squad.size() < 3:
			squad.append(s)
	var site: Dictionary = {"id": "site_loc_test", "mission_type": "crashed_ufo", "difficulty_tier": "cadet", "ufo_tier": 1, "grid_size": 5}
	screen.call("start_mission", state, site, squad)

	loc.call("set_locale", "cs")
	# Find a revealed challenge tile with prominent_tags (or any revealed tile)
	var grid: Dictionary = screen.get("_mission_grid") as Dictionary
	var tiles: Dictionary = grid.get("tiles", {}) as Dictionary
	var target_coords: Vector2i = Vector2i(-1, -1)
	var target_ch: Dictionary = {}
	for coords_v: Variant in tiles.keys():
		var td: Dictionary = tiles[coords_v] as Dictionary
		if not bool(td.get("cleared", false)) and bool(td.get("revealed", false)):
			var ch: Dictionary = td.get("challenge", {}) as Dictionary
			if not ch.is_empty():
				if not (ch.get("prominent_tags", []) as Array).is_empty():
					target_coords = coords_v as Vector2i
					target_ch = ch
					break
				elif target_coords == Vector2i(-1, -1):
					target_coords = coords_v as Vector2i
					target_ch = ch

	if target_coords != Vector2i(-1, -1):
		screen.set("_selected_tile_coords", target_coords)
		var sit_tip: Dictionary = screen.call("_build_situation_button_tooltip") as Dictionary
		var sit_det: String = str(sit_tip.get("details", ""))
		for raw_tag: String in ["BREACH", "SNIPE", "PARLEY", "HACK", "AGILE", "BLITZ"]:
			t.expect_false(sit_det.contains(raw_tag), "Situation tooltip hides raw English tag '%s' in cs" % raw_tag)
		for raw_a: Variant in target_ch.get("approaches", []):
			var a: Dictionary = raw_a as Dictionary
			var en_lbl: String = str(a.get("label", ""))
			var cs_lbl: String = str(loc.call("data_str", "approach", "%s.%s" % [str(target_ch.get("id", "")), str(a.get("id", ""))], "label", en_lbl))
			if not en_lbl.is_empty() and cs_lbl != en_lbl:
				t.expect_false(sit_det.contains(en_lbl), "Situation tooltip uses localized approach label instead of '%s' in cs" % en_lbl)

		var preview: Dictionary = {
			"skill_id": "power_breach",
			"skill_name": "Silový průlom",
			"approach_label": "Průlom",
			"chance": 75,
			"can_use": true,
			"color_band": "high",
			"breakdown": {"base": 40, "attribute_bonus": 24, "skill_bonus": 10, "consumable_bonus": 0, "gear_bonus": 0, "great_match_bonus": 10, "analyzed_bonus": 0, "effective_difficulty": 9},
		}
		var sk_tip: Dictionary = screen.call("_build_skill_tooltip", squad[0], preview, true) as Dictionary
		var sk_det: String = str(sk_tip.get("details", ""))
		t.expect_true(sk_det.contains("Dovednost"), "Mission skill tooltip uses 'Dovednost' in cs")
		t.expect_false(sk_det.contains("Schopnost"), "Mission skill tooltip does not use 'Schopnost' in cs")

	tree.root.remove_child(screen)
	screen.free()


func _test_interception_modal_cs(t: TestContext, game_data: Node, loc: Node, tree: SceneTree) -> void:
	var packed: PackedScene = ResourceLoader.load("res://scenes/geoscape/interception_modal.tscn") as PackedScene
	t.expect_true(packed != null, "interception_modal.tscn loads")
	if packed == null:
		return
	var modal: Control = packed.instantiate() as Control
	tree.root.add_child(modal)

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data)
	var fighter: Dictionary = state.fighters[0]
	var pilot: Dictionary = state.pilots[0]
	var ufo: Dictionary = {
		"id": "ufo_loc_test",
		"ufo_type": "scout",
		"ufo_class_id": "ufo_scout",
		"goal": "scout",
		"tier": 1,
		"pos": Vector2(0.5, 0.5),
	}
	loc.call("set_locale", "cs")
	modal.call("open_interception", sim, fighter, pilot, ufo)

	var labels: Array[String] = []
	_collect_label_texts(modal, labels)
	var joined: String = "\n".join(labels)
	for bad: String in ["evasive_lock", "rapid_fire", "emp_disable", "heavy_burst", "precision_strike", "counter_jam", "ŽB", "Schop."]:
		t.expect_false(joined.contains(bad), "InterceptionModal hides raw/legacy token '%s' in cs" % bad)

	tree.root.remove_child(modal)
	modal.free()


func _test_situation_comic_modal_cs(t: TestContext, loc: Node, tree: SceneTree) -> void:
	var packed: PackedScene = ResourceLoader.load("res://scenes/mission/challenge_comic_modal.tscn") as PackedScene
	t.expect_true(packed != null, "challenge_comic_modal.tscn loads")
	if packed == null:
		return
	var modal: Control = packed.instantiate() as Control
	tree.root.add_child(modal)

	loc.call("set_locale", "cs")
	modal.call("present_situation", {
		"challenge_id": "laser_turret_gate",
		"challenge_name": "Laserová věž",
		"challenge_desc": "Test",
		"tile_type": "alien_guard",
		"tier": 1,
		"fail_damage": 2,
		"prominent_tags": ["emp", "hack"],
		"burst_key": "comic.situation.burst.alien_guard",
		"caption_key": "comic.situation.caption.alien_guard",
	})
	var labels: Array[String] = []
	_collect_label_texts(modal, labels)
	var joined: String = "\n".join(labels)
	t.expect_false(joined.contains("term.tag."), "ChallengeComicModal has no raw term.tag. in cs")
	t.expect_false(joined.contains("HACK"), "ChallengeComicModal hides raw English 'HACK' in cs")
	t.expect_false(joined.contains("schopnost"), "ChallengeComicModal caption uses dovednost not schopnost in cs")

	tree.root.remove_child(modal)
	modal.free()


func _test_encyclopedia_builder_cs(t: TestContext, game_data: Node, loc: Node) -> void:
	loc.call("set_locale", "cs")
	var builder := EncyclopediaBuilder.new(game_data)
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var bad_tokens: Array[String] = [
		"WEAK:", "TAGS:", "PODS ", "SPD ", "DIFF ", "DMG", "EXH +",
		"evasive_lock", "rapid_fire", "plasma_grenade", "steelite", "PRIMARY_ONLY", "term.",
	]
	for cat: String in ["equipment", "interceptors", "skills"]:
		var entries: Array[Dictionary] = builder.build_entries(cat, state)
		for entry: Dictionary in entries:
			var eid: String = str(entry.get("id", ""))
			for raw_s: Variant in entry.get("stats", []):
				var st: String = str(raw_s)
				for bad: String in bad_tokens:
					t.expect_false(st.contains(bad), "Encyclopedia '%s/%s' stat '%s' free of '%s' in cs" % [cat, eid, st, bad])


func _test_cs_canonical_vocabulary(t: TestContext, game_data: Node, loc: Node) -> void:
	loc.call("set_locale", "cs")

	var dec: String = str(loc.call("t", "interceptors.button.decommission", {"credits": 100}))
	t.expect_true(dec.contains("kr.") and not dec.contains("Cr"), "cs decommission uses 'kr.' not 'Cr': '%s'" % dec)

	for xp_key: String in ["soldiers.xp_badge", "soldiers.button.learn", "soldiers.tooltip.attr_summary", "bld.facility_bonus.training_gym"]:
		var v: String = str(loc.call("t", xp_key, {"xp": 10, "cost": 20, "level": 5, "next": 6}))
		t.expect_true(v.contains("ZK"), "cs '%s' uses 'ZK': '%s'" % [xp_key, v])
		t.expect_false(v.contains("XP"), "cs '%s' omits 'XP': '%s'" % [xp_key, v])

	for hp_key: String in ["challenge.penalty.base", "debrief.soldier.stats_line", "intercept.fighter_hp", "geoscape.roster.unit_line"]:
		var v: String = str(loc.call("t", hp_key, {"damage": 2, "bonus": 10, "clears_text": "1", "pct": 80, "xp": 20, "hp": 8, "max_hp": 10, "name": "Rex", "status": "OK"}))
		t.expect_true(v.contains("HP"), "cs '%s' uses 'HP': '%s'" % [hp_key, v])
		t.expect_false(v.contains("ŽB"), "cs '%s' omits 'ŽB': '%s'" % [hp_key, v])

	for sk_key: String in ["soldiers.header.equipped_skills", "soldiers.header.skill_library", "interceptors.header.pilot_skills", "pedia.cat.skills", "skill.tooltip.breakdown_expanded"]:
		var v: String = str(loc.call("t", sk_key, {"count": 1, "max": 4, "active": 1, "max_active": 3, "passive": 0, "max_passive": 1, "soldier": "Rex", "base": 40, "attr": 20, "skill": 10, "consumable": 0, "gear": 0, "match": 0, "analyzed": 0, "diff": 10, "chance": 60}))
		t.expect_false(v.to_lower().contains("schopnost"), "cs '%s' omits 'schopnost': '%s'" % [sk_key, v])

	t.expect_eq(str(loc.call("t", "soldiers.skill_badge.out_of_stock")), "⚠ Není na skladě", "cs out_of_stock badge unified")
	t.expect_eq(str(loc.call("t", "soldiers.skill_badge.locked_needs_research")), "🔒 Vyžaduje výzkum", "cs locked_needs_research badge unified")
	t.expect_eq(str(loc.call("t", "skill.tier.advanced")), "Pokročilá", "cs skill.tier.advanced gender-agrees with dovednost")

	var hf: String = str(loc.call("t", "base.error.hangar_full"))
	t.expect_true(hf.contains("Hangár stíhaček"), "cs base.error.hangar_full uses 'Hangár stíhaček'")
	t.expect_false(hf.contains("hangár pro piloty"), "cs base.error.hangar_full omits 'hangár pro piloty'")

	var tech_role_desc: String = str(loc.call("data_str", "role", "tech", "description", ""))
	t.expect_true(tech_role_desc.contains("zvyšuje"), "cs data.role.tech.description says 'zvyšuje' exhaustion")
	t.expect_false(tech_role_desc.contains("snižuje"), "cs data.role.tech.description omits 'snižuje' exhaustion")

	var g_crash: String = str(loc.call("t", "base.gear_stat.crash", {"val": 10}))
	t.expect_false(g_crash.to_lower().contains("sestřel"), "cs crash-land stat omits 'sestřel': '%s'" % g_crash)
	var odds_line: String = str(loc.call("t", "intercept.skill.odds_line", {"success": 70, "crash": 40}))
	t.expect_true(odds_line.contains("Nouzové přistání"), "cs intercept.skill.odds_line uses 'Nouzové přistání'")
	var dest_cap: String = str(loc.call("tg", "comic.caption.intercept_destroy", "m", {"pilot": "Buzz", "ufo": "UFO", "skill": "Laser", "credits": 100}))
	t.expect_true(dest_cap.to_lower().contains("sestřel") or dest_cap.to_lower().contains("znič"), "cs intercept_destroy uses sestřel/zničení")

	for run_key: String in ["geoscape.button.veteran_restart", "geoscape.run_end.defeat_control"]:
		var rv: String = str(loc.call("t", run_key))
		t.expect_true(rv.to_lower().contains("kampaň") or rv.to_lower().contains("kampan"), "cs '%s' uses kampaň: '%s'" % [run_key, rv])
		t.expect_false(rv.to_lower().contains("výprav"), "cs '%s' omits výprava: '%s'" % [run_key, rv])

	var ko_m: String = str(loc.call("tg", "log.soldier_ko", "m", {"soldier": "Rex"}))
	t.expect_true(ko_m.contains("kampan"), "cs log.soldier_ko (m) uses kampaň: '%s'" % ko_m)
	t.expect_false(ko_m.contains("výprav"), "cs log.soldier_ko (m) omits výprava: '%s'" % ko_m)


func _collect_label_texts(node: Node, out: Array[String]) -> void:
	if node is Label:
		out.append((node as Label).text)
	elif node is Button:
		out.append((node as Button).text)
	for child: Node in node.get_children():
		_collect_label_texts(child, out)
