# res://tests/test_vo_variants.gd
# Test-first QA suite for multi-variant voice-over selection (shuffle-bag with zero
# back-to-back repeats) and 5 Czech variants per challenge result archetype.
extends RefCounted

const CHALLENGE_CUES: Array[String] = [
	"comic_combat_success",
	"comic_combat_fail",
	"comic_sniper_success",
	"comic_sniper_fail",
	"comic_agile_success",
	"comic_agile_fail",
	"comic_tech_success",
	"comic_tech_fail",
	"comic_diplomacy_success",
	"comic_diplomacy_fail",
	"comic_loot_success",
	"comic_loot_fail",
	"comic_objective_success",
	"comic_objective_fail",
	"comic_soldier_ko",
]


func run(t: TestContext, _game_data: Node) -> bool:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return true

	var am: Node = tree.root.get_node_or_null("AudioManager")
	t.expect_true(am != null, "AudioManager autoload exists")
	if am == null:
		return true

	var has_api: bool = (
		am.has_method("resolve_voice_variants")
		and am.has_method("select_voice_variant_path")
		and am.has_method("get_last_played_voice_path")
		and am.has_method("clear_voice_variant_history")
	)
	t.expect_true(has_api, "AudioManager exposes multi-variant voice API")
	if not has_api:
		return true

	_test_variant_discovery(t, am)
	_test_shuffle_bag_no_repeats(t, am)
	_test_play_voice_uses_variants(t, am)
	return true


func _test_variant_discovery(t: TestContext, am: Node) -> void:
	for cue_id: String in CHALLENGE_CUES:
		var cs_vars: Array = am.call("resolve_voice_variants", cue_id, "cs") as Array
		t.expect_eq(cs_vars.size(), 5, "CS cue '%s' has 5 variants" % cue_id)
		var unique: Dictionary = {}
		for p_var: Variant in cs_vars:
			var p: String = str(p_var)
			t.expect_true(ResourceLoader.exists(p), "CS variant exists: %s" % p)
			t.expect_false(unique.has(p), "CS variant path is unique: %s" % p)
			unique[p] = true

		var en_vars: Array = am.call("resolve_voice_variants", cue_id, "en") as Array
		t.expect_eq(en_vars.size(), 1, "EN cue '%s' has 1 clip" % cue_id)
		if en_vars.size() >= 1:
			t.expect_true(ResourceLoader.exists(str(en_vars[0])), "EN clip exists: %s" % str(en_vars[0]))

		var base_cs: String = str(am.call("resolve_voice_path", cue_id, "cs"))
		if cs_vars.size() >= 1:
			t.expect_eq(base_cs, str(cs_vars[0]), "resolve_voice_path keeps returning base path for '%s'" % cue_id)


func _test_shuffle_bag_no_repeats(t: TestContext, am: Node) -> void:
	am.call("clear_voice_variant_history")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242

	var first_cycle: Dictionary = {}
	var prev: String = ""
	for i: int in range(5):
		var chosen: String = str(am.call("select_voice_variant_path", "comic_combat_success", "cs", rng))
		t.expect_false(chosen.is_empty(), "Shuffle-bag draw %d returns valid path" % i)
		t.expect_false(first_cycle.has(chosen), "Shuffle-bag cycle draw %d is unique before refill" % i)
		if not prev.is_empty():
			t.expect_ne(chosen, prev, "No back-to-back repeat on draw %d" % i)
		first_cycle[chosen] = true
		prev = chosen
	t.expect_eq(first_cycle.size(), 5, "Full 5-draw cycle covers all 5 Czech variants")

	# Verify 20 more consecutive draws never repeat back-to-back even across bag refills
	for i: int in range(20):
		var nxt: String = str(am.call("select_voice_variant_path", "comic_combat_success", "cs", rng))
		t.expect_ne(nxt, prev, "Cross-refill draw %d does not repeat previous clip" % i)
		prev = nxt


func _test_play_voice_uses_variants(t: TestContext, am: Node) -> void:
	var prev_st: Dictionary = (am.call("get_settings") as Dictionary).duplicate(true)
	am.call("set_muted", false)
	am.call("set_voice_enabled", true)
	am.call("clear_play_history")
	am.call("clear_voice_variant_history")

	var played_paths: Dictionary = {}
	for i: int in range(5):
		var ok: bool = bool(am.call("play_voice", "comic_combat_success", "cs"))
		t.expect_true(ok, "play_voice('comic_combat_success', 'cs') call %d succeeds" % i)
		var last_p: String = str(am.call("get_last_played_voice_path"))
		t.expect_false(last_p.is_empty(), "get_last_played_voice_path populated on call %d" % i)
		played_paths[last_p] = true

	t.expect_eq(played_paths.size(), 5, "5 consecutive play_voice calls play all 5 distinct CS variants")
	t.expect_true((am.get("play_history") as Array).has("vo:cs:comic_combat_success"), "play_history keeps backwards-compatible cue key")

	am.call("stop_voice")
	am.call("clear_play_history")
	am.call("apply_settings", prev_st)
