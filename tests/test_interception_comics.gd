# res://tests/test_interception_comics.gd
# Test-first QA suite for UFO Interception 4-Panel Comics matching Mission Challenge rules:
#   1. Deterministic pilot skill style classification across all active pilot skills
#   2. 3-tier resolution cascade (exact UFO/skill -> override -> fallback) + situation cascade
#   3. Backwards compatibility of 2-arg resolve_interception_panel()
#   4. data/comic_prompts.json completeness (5 UFOs x situation + 3 styles x 3 outcomes = 50 strips)
#   5. InterceptionModal clickable Situation Comic (Fast Mode bypass) + ChallengeComicModal interception captions
extends RefCounted

const RESOLVER_PATH: String = "res://scripts/mission/challenge_comic_resolver.gd"
const INTERCEPTION_MODAL_PATH: String = "res://scenes/geoscape/interception_modal.tscn"
const PROMPTS_PATH: String = "res://data/comic_prompts.json"

const UFO_TYPES: Array[String] = [
	"scout_saucer",
	"harvester_barge",
	"comms_cruiser",
	"raider_corvette",
	"dreadnought_carrier",
]
const PILOT_STYLES: Array[String] = ["gunnery", "evasion", "systems"]
const OUTCOMES: Array[String] = ["crash", "destroy", "fail"]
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

	_test_all_active_pilot_skills_classify(t, rs, game_data)
	_test_interception_cascade(t, rs, game_data)
	_test_interception_prompts_coverage(t)
	_test_interception_modal_and_captions(t, rs, game_data)
	return true


func _has_script_method(script_obj: GDScript, method_name: String) -> bool:
	for m: Dictionary in script_obj.get_script_method_list():
		if str(m.get("name", "")) == method_name:
			return true
	return false


func _test_all_active_pilot_skills_classify(t: TestContext, rs: GDScript, game_data: Node) -> void:
	t.expect_true(_has_script_method(rs, "resolve_pilot_skill_style"), "ChallengeComicResolver exposes resolve_pilot_skill_style()")
	t.expect_true(_has_script_method(rs, "resolve_interception_situation_comic"), "ChallengeComicResolver exposes resolve_interception_situation_comic()")
	if not _has_script_method(rs, "resolve_pilot_skill_style"):
		return

	var all_ps: Array = game_data.call("get_all_pilot_skills") as Array
	t.expect_true(all_ps.size() >= 8, "GameData exposes pilot skills")
	for raw_sk: Variant in all_ps:
		var sk: Dictionary = raw_sk as Dictionary
		if str(sk.get("skill_tier", "basic")) == "passive":
			continue
		var expected_attr: String = str(sk.get("attribute", "gunnery")).to_lower()
		var resolved: String = str(rs.call("resolve_pilot_skill_style", sk))
		t.expect_true(PILOT_STYLES.has(resolved), "Active pilot skill '%s' maps to valid style '%s'" % [str(sk.get("id", "")), resolved])
		t.expect_eq(resolved, expected_attr, "Active pilot skill '%s' style matches attribute '%s'" % [str(sk.get("id", "")), expected_attr])


func _test_interception_cascade(t: TestContext, rs: GDScript, game_data: Node) -> void:
	# Backwards compatibility for 2-arg call
	var compat: Dictionary = rs.call("resolve_interception_panel", {"ufo_type": "scout_saucer"}, {}) as Dictionary
	t.expect_eq(str(compat.get("panel_id", "")), "intercept_engage", "2-arg engage panel_id preserved")
	t.expect_eq(str(compat.get("texture_path", "")), "res://assets/comics/ufos/scout_saucer.png", "2-arg engage texture_path preserved")

	var sk_gun: Dictionary = game_data.call("get_pilot_skill", "pilot_laser_burst") as Dictionary
	var sk_eva: Dictionary = game_data.call("get_pilot_skill", "pilot_evasive_pass") as Dictionary
	var sk_sys: Dictionary = game_data.call("get_pilot_skill", "pilot_sensor_lock") as Dictionary

	var d_meta: Dictionary = rs.call("resolve_interception_panel", {"ufo_type": "scout_saucer"}, {"outcome_type": "crash_landed"}, sk_gun) as Dictionary
	for req_k: String in [
		"ufo_type", "skill_id", "skill_name", "skill_style", "outcome_key",
		"match_precision", "texture_path", "strip_texture_path", "is_four_panel",
		"panel_id", "vo_cue_id", "burst_key", "caption_key", "accent_color",
	]:
		t.expect_has_key(d_meta, req_k, "resolve_interception_panel() includes '%s'" % req_k)

	# Deterministic 3-tier fixture testing with temporary _qa_ufo_test files
	var tmp_ufo_dir: String = "res://assets/comics/ufos/_qa_ufo_test"
	var tmp_exact: String = tmp_ufo_dir.path_join("gunnery_crash.png")
	var tmp_sit: String = tmp_ufo_dir.path_join("situation.png")
	var tmp_ovr: String = "res://assets/comics/overrides/ufo__qa_ufo_test_destroy.png"
	var src_f: FileAccess = FileAccess.open("res://assets/comics/combat_success.png", FileAccess.READ)
	var sample_bytes: PackedByteArray = src_f.get_buffer(src_f.get_length()) if src_f != null else PackedByteArray()
	if src_f != null:
		src_f.close()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tmp_ufo_dir))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/comics/overrides"))
	for p: String in [tmp_exact, tmp_sit, tmp_ovr]:
		var wf: FileAccess = FileAccess.open(p, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(sample_bytes)
			wf.close()

	var qa_ufo: Dictionary = {"ufo_type": "_qa_ufo_test", "ufo_class_id": "ufo_scout", "goal": "scout", "tier": 1}
	var res_exact: Dictionary = rs.call("resolve_interception_panel", qa_ufo, {"outcome_type": "crash_landed"}, sk_gun) as Dictionary
	t.expect_eq(str(res_exact.get("texture_path", "")), tmp_exact, "Tier 1 exact UFO match resolves to ufos/<type>/<style>_crash.png")
	t.expect_eq(str(res_exact.get("match_precision", "")), "exact_ufo_skill", "Tier 1 sets match_precision == exact_ufo_skill")
	t.expect_eq(str(res_exact.get("outcome_key", "")), "crash", "crash_landed sets outcome_key == crash")

	var res_ovr: Dictionary = rs.call("resolve_interception_panel", qa_ufo, {"outcome_type": "destroyed"}, sk_sys) as Dictionary
	t.expect_eq(str(res_ovr.get("texture_path", "")), tmp_ovr, "Tier 2 override resolves to overrides/ufo_<type>_destroy.png")
	t.expect_eq(str(res_ovr.get("match_precision", "")), "ufo_override", "Tier 2 sets match_precision == ufo_override")
	t.expect_eq(str(res_ovr.get("outcome_key", "")), "destroy", "destroyed sets outcome_key == destroy")

	var res_fb: Dictionary = rs.call("resolve_interception_panel", qa_ufo, {"outcome_type": "failed"}, sk_eva) as Dictionary
	t.expect_eq(str(res_fb.get("match_precision", "")), "archetype_fallback", "Tier 3 sets match_precision == archetype_fallback")
	t.expect_eq(str(res_fb.get("outcome_key", "")), "fail", "failed sets outcome_key == fail")

	if _has_script_method(rs, "resolve_interception_situation_comic"):
		var sit_exact: Dictionary = rs.call("resolve_interception_situation_comic", qa_ufo) as Dictionary
		t.expect_eq(str(sit_exact.get("texture_path", "")), tmp_sit, "UFO situation Tier 1 resolves to ufos/<type>/situation.png")
		var sit_fb: Dictionary = rs.call("resolve_interception_situation_comic", {"ufo_type": "qa_missing_ufo_xyz"}) as Dictionary
		t.expect_eq(str(sit_fb.get("texture_path", "")), "res://assets/comics/situations/tile_alien_guard.png", "Unknown UFO situation falls back to tile_alien_guard.png")

	# Clean up temporary _qa_ufo_test fixtures
	for rm_p: String in [tmp_exact, tmp_sit, tmp_ovr]:
		if FileAccess.file_exists(rm_p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(rm_p))
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(tmp_ufo_dir)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_ufo_dir))

	# All 5 real UFO types x 3 styles x 3 outcomes
	var sk_by_style: Dictionary = {"gunnery": sk_gun, "evasion": sk_eva, "systems": sk_sys}
	var out_map: Dictionary = {
		"crash": {"outcome_type": "crash_landed"},
		"destroy": {"outcome_type": "destroyed"},
		"fail": {"outcome_type": "failed"},
	}
	for ut: String in UFO_TYPES:
		for st: String in PILOT_STYLES:
			for ok_k: String in OUTCOMES:
				var d: Dictionary = rs.call("resolve_interception_panel", {"ufo_type": ut}, out_map[ok_k], sk_by_style[st]) as Dictionary
				var expected_path: String = "res://assets/comics/ufos/%s/%s_%s.png" % [ut, st, ok_k]
				t.expect_eq(str(d.get("skill_style", "")), st, "%s/%s/%s skill_style matches" % [ut, st, ok_k])
				t.expect_eq(str(d.get("outcome_key", "")), ok_k, "%s/%s/%s outcome_key matches" % [ut, st, ok_k])
				t.expect_true(VALID_VO_CUES.has(str(d.get("vo_cue_id", ""))), "%s/%s/%s vo_cue_id valid" % [ut, st, ok_k])
				if FileAccess.file_exists(expected_path):
					t.expect_eq(str(d.get("texture_path", "")), expected_path, "Exact match path for %s/%s_%s" % [ut, st, ok_k])
					t.expect_eq(str(d.get("match_precision", "")), "exact_ufo_skill", "exact_ufo_skill for %s/%s_%s" % [ut, st, ok_k])
					t.expect_true(bool(d.get("is_four_panel", false)), "%s/%s_%s flagged four-panel" % [ut, st, ok_k])
				else:
					t.expect_eq(str(d.get("match_precision", "")), "archetype_fallback", "Clean fallback before generation for %s/%s_%s" % [ut, st, ok_k])


func _test_interception_prompts_coverage(t: TestContext) -> void:
	t.expect_true(FileAccess.file_exists(PROMPTS_PATH), "comic_prompts.json exists")
	if not FileAccess.file_exists(PROMPTS_PATH):
		return
	var f: FileAccess = FileAccess.open(PROMPTS_PATH, FileAccess.READ)
	var doc: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(doc) != TYPE_DICTIONARY:
		t.expect_true(false, "comic_prompts.json parses cleanly")
		return
	var prompts: Dictionary = doc as Dictionary
	t.expect_has_key(prompts, "ufo_visuals", "comic_prompts.json has ufo_visuals")
	t.expect_has_key(prompts, "pilot_action_visuals", "comic_prompts.json has pilot_action_visuals")
	t.expect_has_key(prompts, "interception_matrix", "comic_prompts.json has interception_matrix")
	if not prompts.has("ufo_visuals") or not prompts.has("pilot_action_visuals") or not prompts.has("interception_matrix"):
		return

	var uv: Dictionary = prompts["ufo_visuals"] as Dictionary
	var pav: Dictionary = prompts["pilot_action_visuals"] as Dictionary
	var im: Dictionary = prompts["interception_matrix"] as Dictionary

	for st: String in PILOT_STYLES:
		t.expect_has_key(pav, st, "pilot_action_visuals has '%s'" % st)

	for ut: String in UFO_TYPES:
		t.expect_has_key(uv, ut, "ufo_visuals has '%s'" % ut)
		t.expect_has_key(im, ut, "interception_matrix has '%s'" % ut)
		if not im.has(ut):
			continue
		var entry: Dictionary = im[ut] as Dictionary
		var sit: Dictionary = entry.get("situation", {}) as Dictionary
		t.expect_eq((sit.get("panels", []) as Array).size(), 4, "interception_matrix[%s].situation has 4 panels" % ut)
		var res_map: Dictionary = entry.get("results", {}) as Dictionary
		for st: String in PILOT_STYLES:
			t.expect_has_key(res_map, st, "interception_matrix[%s].results has '%s'" % [ut, st])
			if not res_map.has(st):
				continue
			var st_map: Dictionary = res_map[st] as Dictionary
			for ok_k: String in OUTCOMES:
				var strip: Dictionary = st_map.get(ok_k, {}) as Dictionary
				t.expect_eq((strip.get("panels", []) as Array).size(), 4, "interception_matrix[%s].results[%s][%s] has 4 panels" % [ut, st, ok_k])


func _test_interception_modal_and_captions(t: TestContext, rs: GDScript, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var am: Node = tree.root.get_node_or_null("AudioManager")
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "en"
	var prev_settings: Dictionary = (am.call("get_settings") as Dictionary).duplicate(true) if am != null else {}

	var packed: PackedScene = ResourceLoader.load(INTERCEPTION_MODAL_PATH) as PackedScene
	t.expect_true(packed != null, "interception_modal.tscn loads")
	if packed == null:
		return

	var modal: Control = packed.instantiate() as Control
	tree.root.add_child(modal)

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data)
	var ufo: Dictionary = sim.spawn_ufo("scout", 1, Vector2(0.5, 0.3), Vector2(0.7, 0.3), "scout_saucer")
	var fighter: Dictionary = state.fighters[0]
	var pilot: Dictionary = state.pilots[0] # Vega (f)
	modal.call("open_interception", sim, fighter, pilot, ufo)

	t.expect_true(modal.has_method("get_situation_expand_button"), "InterceptionModal exposes get_situation_expand_button()")
	t.expect_true(modal.has_method("get_comic_modal"), "InterceptionModal exposes get_comic_modal()")
	if not modal.has_method("get_situation_expand_button") or not modal.has_method("get_comic_modal"):
		if loc != null:
			loc.call("set_locale", prev_loc)
		if am != null:
			am.call("apply_settings", prev_settings)
		tree.root.remove_child(modal)
		modal.free()
		return

	var comic_modal: Control = modal.call("get_comic_modal") as Control
	var exp_btn: Button = modal.call("get_situation_expand_button") as Button
	t.expect_true(comic_modal != null, "InterceptionModal hosts ChallengeComicModal")
	t.expect_true(exp_btn != null, "InterceptionModal exposes clickable situation expand button")

	# Fast Mode MUST NOT block manual UFO situation expansion
	if am != null:
		am.call("set_show_challenge_comics", false)
	if exp_btn != null and comic_modal != null:
		exp_btn.pressed.emit()
		t.expect_true(comic_modal.visible, "Situation expand opens comic modal even with Skip Comics ON")
		t.expect_eq(str(comic_modal.call("get_comic_mode")), "situation", "Expanded UFO comic uses situation mode")
		comic_modal.call("dismiss")
		t.expect_false(comic_modal.visible, "Expanded UFO comic dismisses cleanly")

	# Result captions across default, en, cs must reference UFO type AND pilot skill name
	var sk_gun: Dictionary = game_data.call("get_pilot_skill", "pilot_laser_burst") as Dictionary
	var outcome: Dictionary = {"outcome_type": "crash_landed", "roll": 18, "chance": 82, "pilot_xp_gained": 50}
	var desc: Dictionary = rs.call("resolve_interception_panel", ufo, outcome, sk_gun) as Dictionary
	if comic_modal != null and comic_modal.has_method("present_interception"):
		for lc: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", lc)
			var ufo_name: String = str(loc.call("t", "geoscape.ufo_type.scout_saucer", {}, "ufo_type")) if loc != null else "Scout Saucer"
			var sk_name: String = str(loc.call("data_str", "pilot_skill", "pilot_laser_burst", "name", "Twin Laser Burst")) if loc != null else "Twin Laser Burst"
			comic_modal.call("present_interception", desc, pilot, fighter, ufo, outcome, false)
			var cap: String = str(comic_modal.call("get_caption_text"))
			t.expect_true(cap.contains(ufo_name), "Interception caption in '%s' mentions UFO '%s' (got: %s)" % [lc, ufo_name, cap])
			t.expect_true(cap.contains(sk_name), "Interception caption in '%s' mentions skill '%s' (got: %s)" % [lc, sk_name, cap])
			t.expect_true(bool(comic_modal.call("is_four_panel_active")), "Interception modal uses 4-panel reveal in '%s'" % lc)
			comic_modal.call("advance_or_dismiss")
			t.expect_eq(int(comic_modal.call("get_revealed_panel_count")), 4, "First advance snaps interception comic to 4 panels")
			comic_modal.call("advance_or_dismiss")
			t.expect_false(comic_modal.visible, "Second advance dismisses interception comic in '%s'" % lc)
	else:
		t.expect_true(false, "ChallengeComicModal exposes present_interception()")

	if loc != null:
		loc.call("set_locale", prev_loc)
	if am != null:
		am.call("stop_voice")
		am.call("apply_settings", prev_settings)
	tree.root.remove_child(modal)
	modal.free()
