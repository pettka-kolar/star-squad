# res://tests/test_challenge_skill_comics.gd
# Test-first QA suite for Challenge x Skill-Type x Outcome 4-panel comics:
#   1. Deterministic skill style classification across every active skill in skills.json
#   2. 3-tier resolution cascade (exact challenge/skill -> override -> archetype fallback)
#      plus KO priority and 15-cue VO compatibility
#   3. Situation comic 3-tier resolution cascade
#   4. data/comic_prompts.json completeness across all 19 challenges & priority styles
#   5. ChallengeComicModal challenge-aware captions in default, en, and cs locales
extends RefCounted

const RESOLVER_PATH: String = "res://scripts/mission/challenge_comic_resolver.gd"
const MODAL_SCENE_PATH: String = "res://scenes/mission/challenge_comic_modal.tscn"
const PROMPTS_PATH: String = "res://data/comic_prompts.json"

const VALID_STYLES: Array[String] = ["combat", "sniper", "agile", "tech", "diplomacy"]
const VALID_VO_CUES: Array[String] = [
	"comic_combat_success", "comic_combat_fail",
	"comic_sniper_success", "comic_sniper_fail",
	"comic_agile_success", "comic_agile_fail",
	"comic_tech_success", "comic_tech_fail",
	"comic_diplomacy_success", "comic_diplomacy_fail",
	"comic_loot_success", "comic_loot_fail",
	"comic_objective_success", "comic_objective_fail",
	"comic_soldier_ko",
]


func run(t: TestContext, game_data: Node) -> bool:
	var rs: GDScript = ResourceLoader.load(RESOLVER_PATH) as GDScript
	t.expect_true(rs != null, "ChallengeComicResolver loads cleanly")
	if rs == null:
		return true

	_test_all_active_skills_classify(t, rs, game_data)
	_test_three_tier_cascade(t, rs, game_data)
	_test_comic_prompts_coverage(t, rs, game_data)
	_test_modal_challenge_skill_captions(t, rs, game_data)
	return true


func _has_script_method(script_obj: GDScript, method_name: String) -> bool:
	for m: Dictionary in script_obj.get_script_method_list():
		if str(m.get("name", "")) == method_name:
			return true
	return false


func _test_all_active_skills_classify(t: TestContext, rs: GDScript, game_data: Node) -> void:
	t.expect_true(_has_script_method(rs, "resolve_skill_style"), "ChallengeComicResolver exposes resolve_skill_style()")
	t.expect_true(_has_script_method(rs, "get_priority_skill_styles_for_challenge"), "ChallengeComicResolver exposes get_priority_skill_styles_for_challenge()")
	if not _has_script_method(rs, "resolve_skill_style"):
		return

	var skills_map: Dictionary = game_data.get("skills_by_id") as Dictionary
	t.expect_true(skills_map.size() >= 20, "GameData exposes all skills")
	for sid_var: Variant in skills_map:
		var sk: Dictionary = skills_map[sid_var] as Dictionary
		if str(sk.get("skill_tier", "basic")) == "passive":
			continue
		var style: String = str(rs.call("resolve_skill_style", sk))
		t.expect_true(VALID_STYLES.has(style), "Active skill '%s' maps to valid style '%s'" % [str(sid_var), style])

	var expected_map: Dictionary = {
		"power_breach": "combat",
		"blitz_rush": "combat",
		"breach_charge": "combat",
		"cryo_slam": "combat",
		"pinpoint_shot": "sniper",
		"snap_ambush": "sniper",
		"killzone_focus": "sniper",
		"acrobatic_vault": "agile",
		"flash_dash": "agile",
		"quick_hack": "tech",
		"tactical_scan": "tech",
		"emp_charge": "tech",
		"master_override": "tech",
		"friendly_wave": "diplomacy",
		"warning_shot": "diplomacy",
		"translator_pulse": "diplomacy",
		"peace_holo_gift": "diplomacy",
	}
	for sid: String in expected_map:
		var sk: Dictionary = game_data.call("get_skill", sid) as Dictionary
		t.expect_eq(str(rs.call("resolve_skill_style", sk)), str(expected_map[sid]), "Skill '%s' style == '%s'" % [sid, str(expected_map[sid])])


func _test_three_tier_cascade(t: TestContext, rs: GDScript, game_data: Node) -> void:
	var drone: Dictionary = game_data.call("get_challenge", "zippy_ambush_drone") as Dictionary
	var brute: Dictionary = game_data.call("get_challenge", "bubble_shield_brute") as Dictionary
	var envoy: Dictionary = game_data.call("get_challenge", "grumpy_alien_envoy") as Dictionary
	var goo: Dictionary = game_data.call("get_challenge", "bubbling_goo_crater") as Dictionary
	var core: Dictionary = game_data.call("get_challenge", "mothership_overmind_core") as Dictionary

	var sk_emp: Dictionary = game_data.call("get_skill", "emp_charge") as Dictionary
	var sk_sniper: Dictionary = game_data.call("get_skill", "pinpoint_shot") as Dictionary
	var sk_combat: Dictionary = game_data.call("get_skill", "power_breach") as Dictionary
	var sk_diplo: Dictionary = game_data.call("get_skill", "friendly_wave") as Dictionary

	var rex: Dictionary = {"id": "rex", "name": "Rex", "gender": "m", "role": "assault"}
	var d_meta: Dictionary = rs.call("resolve_panel", drone, sk_emp, {"success": true}, rex) as Dictionary
	for req_key: String in [
		"challenge_id", "skill_style", "outcome_key", "match_precision",
		"texture_path", "panel_id", "vo_cue_id", "burst_key", "caption_key", "accent_color",
	]:
		t.expect_has_key(d_meta, req_key, "resolve_panel() includes '%s'" % req_key)

	# Guaranteed unmatched challenge falls back cleanly to archetype_fallback
	var unmatched: Dictionary = rs.call("resolve_panel", {"id": "qa_nonexistent_challenge", "tile_type": "open_terrain"}, sk_diplo, {"success": true}, rex) as Dictionary
	t.expect_eq(str(unmatched.get("match_precision", "")), "archetype_fallback", "Unmatched pair uses archetype_fallback")
	t.expect_eq(str(unmatched.get("texture_path", "")), "res://assets/comics/diplomacy_success.png", "Unmatched diplomacy falls back to diplomacy_success.png")

	# Full matrix generated: bubbling_goo_crater + diplomacy now resolves exact_challenge_skill
	var goo_diplo: Dictionary = rs.call("resolve_panel", goo, sk_diplo, {"success": true}, rex) as Dictionary
	if FileAccess.file_exists("res://assets/comics/challenges/bubbling_goo_crater/diplomacy_success.png"):
		t.expect_eq(str(goo_diplo.get("match_precision", "")), "exact_challenge_skill", "Generated bubbling_goo_crater/diplomacy_success uses exact_challenge_skill")
		t.expect_eq(str(goo_diplo.get("texture_path", "")), "res://assets/comics/challenges/bubbling_goo_crater/diplomacy_success.png", "Generated bubbling_goo_crater/diplomacy_success path matches")

	# Deterministic 3-tier fixture testing with temporary _qa_cascade_test files
	var tmp_ch_dir: String = "res://assets/comics/challenges/_qa_cascade_test"
	var tmp_exact: String = tmp_ch_dir.path_join("tech_success.png")
	var tmp_ko: String = tmp_ch_dir.path_join("ko.png")
	var tmp_sit: String = tmp_ch_dir.path_join("situation.png")
	var tmp_ovr: String = "res://assets/comics/overrides/_qa_cascade_test_fail.png"
	var src_f: FileAccess = FileAccess.open("res://assets/comics/tech_success.png", FileAccess.READ)
	var sample_bytes: PackedByteArray = src_f.get_buffer(src_f.get_length()) if src_f != null else PackedByteArray()
	if src_f != null:
		src_f.close()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tmp_ch_dir))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/comics/overrides"))
	for p: String in [tmp_exact, tmp_ko, tmp_sit, tmp_ovr]:
		var wf: FileAccess = FileAccess.open(p, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(sample_bytes)
			wf.close()

	var qa_ch: Dictionary = {"id": "_qa_cascade_test", "tile_type": "alien_guard", "name": "QA Test"}
	var res_exact: Dictionary = rs.call("resolve_panel", qa_ch, sk_emp, {"success": true}, rex) as Dictionary
	t.expect_eq(str(res_exact.get("texture_path", "")), tmp_exact, "Tier 1 exact match resolves to challenges/<cid>/<style>_success.png")
	t.expect_eq(str(res_exact.get("match_precision", "")), "exact_challenge_skill", "Tier 1 sets match_precision == exact_challenge_skill")

	var res_ovr: Dictionary = rs.call("resolve_panel", qa_ch, sk_emp, {"success": false}, rex) as Dictionary
	t.expect_eq(str(res_ovr.get("texture_path", "")), tmp_ovr, "Tier 2 override resolves to overrides/<cid>_fail.png")
	t.expect_eq(str(res_ovr.get("match_precision", "")), "challenge_override", "Tier 2 sets match_precision == challenge_override")

	var res_fb: Dictionary = rs.call("resolve_panel", qa_ch, sk_sniper, {"success": true}, rex) as Dictionary
	t.expect_eq(str(res_fb.get("texture_path", "")), "res://assets/comics/sniper_success.png", "Tier 3 fallback resolves to sniper_success.png")
	t.expect_eq(str(res_fb.get("match_precision", "")), "archetype_fallback", "Tier 3 sets match_precision == archetype_fallback")

	var res_ko: Dictionary = rs.call("resolve_panel", qa_ch, sk_combat, {"success": false, "knocked_out_for_run": true}, rex) as Dictionary
	t.expect_eq(str(res_ko.get("texture_path", "")), tmp_ko, "KO Tier 1 resolves to challenges/<cid>/ko.png")
	t.expect_eq(str(res_ko.get("outcome_key", "")), "ko", "KO fixture sets outcome_key == ko")
	t.expect_eq(str(res_ko.get("vo_cue_id", "")), "comic_soldier_ko", "KO fixture keeps vo_cue_id == comic_soldier_ko")
	t.expect_eq(str(res_ko.get("match_precision", "")), "exact_challenge_skill", "KO fixture sets match_precision == exact_challenge_skill")

	var sit_qa: Dictionary = rs.call("resolve_situation_comic", qa_ch, {}) as Dictionary
	t.expect_eq(str(sit_qa.get("texture_path", "")), tmp_sit, "Situation Tier 1 resolves to challenges/<cid>/situation.png")

	# Clean up all temporary _qa_cascade_test files & folder
	for rm_p: String in [tmp_exact, tmp_ko, tmp_sit, tmp_ovr]:
		if FileAccess.file_exists(rm_p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(rm_p))
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(tmp_ch_dir)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_ch_dir))

	# Pilot pairs: validate exact path if generated on disk, otherwise clean archetype fallback
	var pilot_checks: Array[Dictionary] = [
		{"ch": drone, "sk": sk_sniper, "style": "sniper"},
		{"ch": drone, "sk": sk_emp, "style": "tech"},
		{"ch": brute, "sk": sk_combat, "style": "combat"},
		{"ch": brute, "sk": sk_emp, "style": "tech"},
		{"ch": envoy, "sk": sk_diplo, "style": "diplomacy"},
		{"ch": envoy, "sk": sk_combat, "style": "combat"},
	]
	for pc: Dictionary in pilot_checks:
		var ch: Dictionary = pc["ch"] as Dictionary
		var sk: Dictionary = pc["sk"] as Dictionary
		var cid: String = str(ch["id"])
		var st: String = str(pc["style"])
		for succ: bool in [true, false]:
			var out_k: String = "success" if succ else "fail"
			var desc: Dictionary = rs.call("resolve_panel", ch, sk, {"success": succ, "knocked_out_for_run": false}, rex) as Dictionary
			var exact_path: String = "res://assets/comics/challenges/%s/%s_%s.png" % [cid, st, out_k]
			t.expect_eq(str(desc.get("skill_style", "")), st, "%s/%s skill_style matches" % [cid, st])
			t.expect_eq(str(desc.get("outcome_key", "")), out_k, "%s/%s/%s outcome_key matches" % [cid, st, out_k])
			t.expect_true(VALID_VO_CUES.has(str(desc.get("vo_cue_id", ""))), "%s/%s/%s vo_cue_id stays in 15-cue set" % [cid, st, out_k])
			if FileAccess.file_exists(exact_path):
				t.expect_eq(str(desc.get("texture_path", "")), exact_path, "Exact match path for %s/%s_%s" % [cid, st, out_k])
				t.expect_eq(str(desc.get("match_precision", "")), "exact_challenge_skill", "match_precision == exact_challenge_skill for %s/%s_%s" % [cid, st, out_k])
			else:
				t.expect_eq(str(desc.get("match_precision", "")), "archetype_fallback", "Graceful fallback when %s/%s_%s not yet generated" % [cid, st, out_k])
			t.expect_true(bool(desc.get("is_four_panel", false)), "%s/%s_%s is flagged four-panel" % [cid, st, out_k])

	# KO priority retains soldier_ko cue
	var ko_desc: Dictionary = rs.call("resolve_panel", brute, sk_combat, {"success": false, "knocked_out_for_run": true}, rex) as Dictionary
	t.expect_eq(str(ko_desc.get("outcome_key", "")), "ko", "KO sets outcome_key == 'ko'")
	t.expect_eq(str(ko_desc.get("vo_cue_id", "")), "comic_soldier_ko", "KO keeps vo_cue_id == 'comic_soldier_ko'")
	t.expect_eq(str(ko_desc.get("panel_id", "")), "soldier_ko", "KO keeps panel_id == 'soldier_ko'")

	# Situation 3-tier cascade on real challenges
	var sit_drone: Dictionary = rs.call("resolve_situation_comic", drone, {}) as Dictionary
	var drone_exact_sit: String = "res://assets/comics/challenges/zippy_ambush_drone/situation.png"
	var expected_drone_sit: String = drone_exact_sit if FileAccess.file_exists(drone_exact_sit) else "res://assets/comics/situations/zippy_ambush_drone.png"
	t.expect_eq(
		str(sit_drone.get("texture_path", "")),
		expected_drone_sit,
		"zippy_ambush_drone situation uses highest available tier"
	)
	var sit_core: Dictionary = rs.call("resolve_situation_comic", core, {}) as Dictionary
	var core_exact_sit: String = "res://assets/comics/challenges/mothership_overmind_core/situation.png"
	var expected_core_sit: String = core_exact_sit if FileAccess.file_exists(core_exact_sit) else "res://assets/comics/situations/mothership_overmind_core.png"
	t.expect_eq(
		str(sit_core.get("texture_path", "")),
		expected_core_sit,
		"mothership_overmind_core falls back to situations/<cid>.png"
	)
	var sit_unk: Dictionary = rs.call("resolve_situation_comic", {"id": "qa_missing_xyz", "tile_type": "alien_tech"}, {}) as Dictionary
	t.expect_eq(
		str(sit_unk.get("texture_path", "")),
		"res://assets/comics/situations/tile_alien_tech.png",
		"Unknown challenge falls back to situations/tile_<tile_type>.png"
	)


func _test_comic_prompts_coverage(t: TestContext, rs: GDScript, game_data: Node) -> void:
	t.expect_true(FileAccess.file_exists(PROMPTS_PATH), "comic_prompts.json exists")
	if not FileAccess.file_exists(PROMPTS_PATH):
		return
	var f: FileAccess = FileAccess.open(PROMPTS_PATH, FileAccess.READ)
	var doc: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	t.expect_true(typeof(doc) == TYPE_DICTIONARY, "comic_prompts.json parses cleanly")
	if typeof(doc) != TYPE_DICTIONARY:
		return
	var prompts: Dictionary = doc as Dictionary
	t.expect_has_key(prompts, "challenge_visuals", "comic_prompts.json has challenge_visuals")
	t.expect_has_key(prompts, "skill_action_visuals", "comic_prompts.json has skill_action_visuals")
	t.expect_has_key(prompts, "challenge_matrix", "comic_prompts.json has challenge_matrix")
	if not prompts.has("challenge_visuals") or not prompts.has("skill_action_visuals") or not prompts.has("challenge_matrix"):
		return

	var sav: Dictionary = prompts["skill_action_visuals"] as Dictionary
	for st: String in VALID_STYLES:
		t.expect_has_key(sav, st, "skill_action_visuals has '%s'" % st)

	var cv: Dictionary = prompts["challenge_visuals"] as Dictionary
	var cm: Dictionary = prompts["challenge_matrix"] as Dictionary
	var ch_map: Dictionary = game_data.get("challenges_by_id") as Dictionary
	var can_get_prio: bool = _has_script_method(rs, "get_priority_skill_styles_for_challenge")

	for cid_var: Variant in ch_map:
		var cid: String = str(cid_var)
		var ch: Dictionary = ch_map[cid_var] as Dictionary
		t.expect_has_key(cv, cid, "challenge_visuals covers '%s'" % cid)
		if cv.has(cid):
			var c_vis: Dictionary = cv[cid] as Dictionary
			t.expect_false(str(c_vis.get("subject", "")).is_empty(), "challenge_visuals[%s].subject non-empty" % cid)
			t.expect_false(str(c_vis.get("weak_point", "")).is_empty(), "challenge_visuals[%s].weak_point non-empty" % cid)
			t.expect_false(str(c_vis.get("environment", "")).is_empty(), "challenge_visuals[%s].environment non-empty" % cid)

		t.expect_has_key(cm, cid, "challenge_matrix covers '%s'" % cid)
		if not cm.has(cid):
			continue
		var entry: Dictionary = cm[cid] as Dictionary
		var sit: Dictionary = entry.get("situation", {}) as Dictionary
		t.expect_eq((sit.get("panels", []) as Array).size(), 4, "challenge_matrix[%s].situation has 4 panels" % cid)
		var results: Dictionary = entry.get("results", {}) as Dictionary
		if can_get_prio:
			var prio: Array = rs.call("get_priority_skill_styles_for_challenge", ch) as Array
			t.expect_true(prio.size() > 0, "Challenge '%s' has >= 1 priority skill style" % cid)
			for pstyle_var: Variant in prio:
				var pstyle: String = str(pstyle_var)
				t.expect_has_key(results, pstyle, "challenge_matrix[%s].results has priority style '%s'" % [cid, pstyle])
				if results.has(pstyle):
					var pair: Dictionary = results[pstyle] as Dictionary
					for ok_k: String in ["success", "fail"]:
						var strip: Dictionary = pair.get(ok_k, {}) as Dictionary
						var ps: Array = strip.get("panels", []) as Array
						t.expect_eq(ps.size(), 4, "challenge_matrix[%s].results[%s][%s] has 4 panels" % [cid, pstyle, ok_k])


func _test_modal_challenge_skill_captions(t: TestContext, rs: GDScript, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var am: Node = tree.root.get_node_or_null("AudioManager")
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "en"
	var prev_settings: Dictionary = (am.call("get_settings") as Dictionary).duplicate(true) if am != null else {}

	var packed: PackedScene = ResourceLoader.load(MODAL_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "challenge_comic_modal.tscn loads")
	if packed == null:
		return

	var modal: Control = packed.instantiate() as Control
	tree.root.add_child(modal)

	var drone: Dictionary = game_data.call("get_challenge", "zippy_ambush_drone") as Dictionary
	var sk_emp: Dictionary = game_data.call("get_skill", "emp_charge") as Dictionary
	var sk_sniper: Dictionary = game_data.call("get_skill", "pinpoint_shot") as Dictionary
	var pip: Dictionary = {"id": "pip", "name": "Pip", "gender": "m", "role": "tech"}
	var nova: Dictionary = {"id": "nova", "name": "Nova", "gender": "f", "role": "sniper"}

	var cases: Array[Dictionary] = [
		{"sk": sk_emp, "s": pip, "out": {"success": true, "roll": 18, "chance": 88, "xp_gained": 25, "credits_gained": 30}},
		{"sk": sk_sniper, "s": nova, "out": {"success": false, "roll": 92, "chance": 65, "damage_taken": 2, "next_attempt_analyzed_bonus": 10}},
	]

	for lc: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", lc)
		var ch_name: String = str(loc.call("data_str", "challenge", "zippy_ambush_drone", "name", "Zippy Hover-Drone")) if loc != null else "Zippy Hover-Drone"
		for c: Dictionary in cases:
			var sk: Dictionary = c["sk"] as Dictionary
			var sid: String = str(sk["id"])
			var sk_name: String = str(loc.call("data_str", "skill", sid, "name", str(sk["name"]))) if loc != null else str(sk["name"])
			var desc: Dictionary = rs.call("resolve_panel", drone, sk, c["out"], c["s"]) as Dictionary
			modal.call("present", desc, c["s"], drone, c["out"])
			var cap: String = str(modal.call("get_caption_text"))
			t.expect_true(cap.contains(ch_name), "Caption in '%s' mentions challenge '%s' (got: %s)" % [lc, ch_name, cap])
			t.expect_true(cap.contains(sk_name), "Caption in '%s' mentions skill '%s' (got: %s)" % [lc, sk_name, cap])
			t.expect_true(bool(modal.call("is_four_panel_active")), "Modal uses 4-panel reveal for '%s' in '%s'" % [sid, lc])
			modal.call("dismiss")

	if loc != null:
		loc.call("set_locale", prev_loc)
	if am != null:
		am.call("stop_voice")
		am.call("apply_settings", prev_settings)
	tree.root.remove_child(modal)
	modal.free()
