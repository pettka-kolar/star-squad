# res://tests/test_challenge_vo.gd
# Test-first QA suite for Challenge Result Comic Voice-Overs (Priority 2):
# ChallengeComicResolver vo_cue_id routing, AudioManager EN/CS/default path resolution,
# ChallengeComicModal live playback / locale switch / replay button / dismiss stop,
# and Fast Mode skip suppression with zero orphan-node leaks.
extends RefCounted

const MODAL_SCENE_PATH: String = "res://scenes/mission/challenge_comic_modal.tscn"
const MISSION_SCENE_PATH: String = "res://scenes/mission/mission_screen.tscn"

const ALL_ARCHETYPE_CASES: Array[Dictionary] = [
	{
		"panel_id": "combat_success",
		"ch": {"id": "unknown_guard", "tile_type": "alien_guard"},
		"sk": {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat", "breach"]},
		"out": {"success": true},
	},
	{
		"panel_id": "combat_fail",
		"ch": {"id": "unknown_guard", "tile_type": "alien_guard"},
		"sk": {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat", "breach"]},
		"out": {"success": false, "knocked_out_for_run": false},
	},
	{
		"panel_id": "sniper_success",
		"ch": {"id": "unknown_turret", "tile_type": "alien_guard"},
		"sk": {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe", "precision"]},
		"out": {"success": true},
	},
	{
		"panel_id": "sniper_fail",
		"ch": {"id": "unknown_turret", "tile_type": "alien_guard"},
		"sk": {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe", "precision"]},
		"out": {"success": false, "knocked_out_for_run": false},
	},
	{
		"panel_id": "agile_success",
		"ch": {"id": "unknown_crater", "tile_type": "open_terrain"},
		"sk": {"id": "acrobatic_vault", "primary_attribute": "reflex", "action_tags": ["agile", "bypass"]},
		"out": {"success": true},
	},
	{
		"panel_id": "agile_fail",
		"ch": {"id": "unknown_crater", "tile_type": "open_terrain"},
		"sk": {"id": "acrobatic_vault", "primary_attribute": "reflex", "action_tags": ["agile", "bypass"]},
		"out": {"success": false, "knocked_out_for_run": false},
	},
	{
		"panel_id": "tech_success",
		"ch": {"id": "unknown_door", "tile_type": "alien_tech"},
		"sk": {"id": "quick_hack", "primary_attribute": "tech", "action_tags": ["hack", "tech"]},
		"out": {"success": true},
	},
	{
		"panel_id": "tech_fail",
		"ch": {"id": "unknown_door", "tile_type": "alien_tech"},
		"sk": {"id": "quick_hack", "primary_attribute": "tech", "action_tags": ["hack", "tech"]},
		"out": {"success": false, "knocked_out_for_run": false},
	},
	{
		"panel_id": "diplomacy_success",
		"ch": {"id": "unknown_botanist", "tile_type": "contact_zone"},
		"sk": {"id": "friendly_wave", "primary_attribute": "charm", "action_tags": ["parley", "diplomacy"]},
		"out": {"success": true},
	},
	{
		"panel_id": "diplomacy_fail",
		"ch": {"id": "unknown_envoy", "tile_type": "contact_zone"},
		"sk": {"id": "friendly_wave", "primary_attribute": "charm", "action_tags": ["parley", "diplomacy"]},
		"out": {"success": false, "knocked_out_for_run": false},
	},
	{
		"panel_id": "loot_success",
		"ch": {"id": "unknown_pod", "tile_type": "loot_cache"},
		"sk": {"id": "quick_hack", "primary_attribute": "tech", "action_tags": ["hack"]},
		"out": {"success": true},
	},
	{
		"panel_id": "loot_fail",
		"ch": {"id": "unknown_pod", "tile_type": "loot_cache"},
		"sk": {"id": "quick_hack", "primary_attribute": "tech", "action_tags": ["hack"]},
		"out": {"success": false, "knocked_out_for_run": false},
	},
	{
		"panel_id": "objective_success",
		"ch": {"id": "unknown_core", "tile_type": "objective"},
		"sk": {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe"]},
		"out": {"success": true},
	},
	{
		"panel_id": "objective_fail",
		"ch": {"id": "unknown_core", "tile_type": "objective"},
		"sk": {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe"]},
		"out": {"success": false, "knocked_out_for_run": false},
	},
	{
		"panel_id": "soldier_ko",
		"ch": {"id": "unknown_core", "tile_type": "objective"},
		"sk": {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat"]},
		"out": {"success": false, "knocked_out_for_run": true},
	},
]


func run(t: TestContext, _game_data: Node) -> bool:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return true

	var am: Node = tree.root.get_node_or_null("AudioManager")
	var loc: Node = tree.root.get_node_or_null("Loc")
	t.expect_true(am != null, "AudioManager autoload exists")
	if am == null:
		return true

	var prev_settings: Dictionary = (am.call("get_settings") as Dictionary).duplicate(true)
	var prev_locale: String = str(loc.call("get_locale")) if loc != null else "en"

	_test_resolver_vo_cue_ids(t)
	_test_voice_path_resolution_all_15(t, am)
	_test_comic_modal_vo_playback_and_locale_switch(t, am, loc, tree)
	_test_skip_mode_suppresses_comic_vo(t, am, tree)

	if loc != null:
		loc.call("set_locale", prev_locale)
	am.call("stop_voice")
	am.call("apply_settings", prev_settings)
	am.call("clear_play_history")
	return true


func _test_resolver_vo_cue_ids(t: TestContext) -> void:
	var rex: Dictionary = {"id": "rex", "name": "Rex", "gender": "m", "role": "assault"}
	for c: Dictionary in ALL_ARCHETYPE_CASES:
		var panel_id: String = str(c["panel_id"])
		var expected_cue: String = "comic_" + panel_id
		var desc: Dictionary = ChallengeComicResolver.resolve_panel(c["ch"], c["sk"], c["out"], rex)
		t.expect_has_key(desc, "vo_cue_id", "resolve_panel() exposes vo_cue_id for '%s'" % panel_id)
		t.expect_eq(str(desc.get("vo_cue_id", "")), expected_cue, "vo_cue_id matches '%s' for '%s'" % [expected_cue, panel_id])


func _test_voice_path_resolution_all_15(t: TestContext, am: Node) -> void:
	for c: Dictionary in ALL_ARCHETYPE_CASES:
		var panel_id: String = str(c["panel_id"])
		var cue_id: String = "comic_" + panel_id
		var p_en: String = str(am.call("resolve_voice_path", cue_id, "en"))
		var p_cs: String = str(am.call("resolve_voice_path", cue_id, "cs"))
		var p_def: String = str(am.call("resolve_voice_path", cue_id, "default"))
		var en_exists: bool = not p_en.is_empty() and (ResourceLoader.exists(p_en) or FileAccess.file_exists(p_en))
		var cs_exists: bool = not p_cs.is_empty() and (ResourceLoader.exists(p_cs) or FileAccess.file_exists(p_cs))
		t.expect_true(en_exists, "EN challenge VO exists for '%s' (%s)" % [cue_id, p_en])
		t.expect_true(cs_exists, "CS challenge VO exists for '%s' (%s)" % [cue_id, p_cs])
		t.expect_ne(p_en, p_cs, "EN and CS challenge VO are distinct for '%s'" % cue_id)
		t.expect_eq(p_def, p_en, "WIP 'default' locale falls back to EN challenge VO for '%s'" % cue_id)


func _test_comic_modal_vo_playback_and_locale_switch(t: TestContext, am: Node, loc: Node, tree: SceneTree) -> void:
	var packed: PackedScene = ResourceLoader.load(MODAL_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "challenge_comic_modal.tscn loads")
	if packed == null:
		return

	if loc != null:
		loc.call("set_locale", "en")
	am.call("set_muted", false)
	am.call("set_voice_enabled", true)
	am.call("stop_voice")
	am.call("clear_play_history")

	var modal: Control = packed.instantiate() as Control
	tree.root.add_child(modal)

	var rex: Dictionary = {"id": "rex", "name": "Rex", "gender": "m", "role": "assault"}
	var ch: Dictionary = {"id": "bug_eyed_patrol", "tile_type": "alien_guard"}
	var sk: Dictionary = {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat", "breach"]}
	var out: Dictionary = {"success": true, "roll": 22, "chance": 85, "xp_gained": 35, "credits_gained": 60}
	var desc: Dictionary = ChallengeComicResolver.resolve_panel(ch, sk, out, rex)

	modal.call("present", desc, rex, ch, out)
	t.expect_true(
		(am.get("play_history") as Array).has("vo:en:comic_combat_success"),
		"ChallengeComicModal.present() plays vo:en:comic_combat_success"
	)
	t.expect_true(bool(am.call("is_voice_playing")), "Voice is playing after ChallengeComicModal.present()")

	if loc != null:
		loc.call("set_locale", "cs")
	t.expect_true(
		(am.get("play_history") as Array).has("vo:cs:comic_combat_success"),
		"Switching locale to CS while modal open plays vo:cs:comic_combat_success"
	)

	t.expect_true(modal.has_method("get_replay_voice_button"), "ChallengeComicModal exposes get_replay_voice_button()")
	if modal.has_method("get_replay_voice_button"):
		var replay_btn: Button = modal.call("get_replay_voice_button") as Button
		t.expect_true(replay_btn != null, "ChallengeComicModal Replay Voice button exists")
		if replay_btn != null:
			am.call("clear_play_history")
			replay_btn.pressed.emit()
			t.expect_true(
				(am.get("play_history") as Array).has("vo:cs:comic_combat_success"),
				"Replay Voice button replays vo:cs:comic_combat_success"
			)

	modal.call("dismiss")
	t.expect_false(bool(am.call("is_voice_playing")), "ChallengeComicModal.dismiss() stops voice cleanly")

	tree.root.remove_child(modal)
	modal.free()


func _test_skip_mode_suppresses_comic_vo(t: TestContext, am: Node, tree: SceneTree) -> void:
	t.expect_true(
		ChallengeComicResolver.should_skip_comics({"show_challenge_comics": false}, true),
		"Skip mode skips comics when show_challenge_comics == false"
	)
	var packed: PackedScene = ResourceLoader.load(MISSION_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "mission_screen.tscn loads")
	if packed == null:
		return

	var mission: Control = packed.instantiate() as Control
	tree.root.add_child(mission)

	am.call("set_muted", false)
	am.call("set_voice_enabled", true)
	am.call("set_show_challenge_comics", false)
	am.call("stop_voice")
	am.call("clear_play_history")

	var rex: Dictionary = {"id": "rex", "name": "Rex", "gender": "m", "role": "assault"}
	var ch: Dictionary = {"id": "bug_eyed_patrol", "tile_type": "alien_guard"}
	var sk: Dictionary = {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat", "breach"]}
	var out: Dictionary = {"success": true}
	var shown: bool = bool(mission.call("_maybe_present_comic", ch, sk, out, rex))
	t.expect_false(shown, "_maybe_present_comic() returns false when comics are skipped")

	var played_vo: bool = false
	for item: Variant in am.get("play_history") as Array:
		if str(item).begins_with("vo:"):
			played_vo = true
			break
	t.expect_false(played_vo, "Skip mode triggers zero comic VO clips")

	tree.root.remove_child(mission)
	mission.free()
