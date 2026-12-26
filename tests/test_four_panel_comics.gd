# res://tests/test_four_panel_comics.gd
# Test-first QA suite for 4-panel stitched comic strips (2x2), Situation Comics,
# progressive panel reveal, dual modal mode (result vs situation), and clickable
# MissionScreen situation artwork (including Fast-Mode manual bypass).
extends RefCounted

const MODAL_SCENE_PATH: String = "res://scenes/mission/challenge_comic_modal.tscn"
const MISSION_SCENE_PATH: String = "res://scenes/mission/mission_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	_test_manifest_and_asset_library(t)
	_test_situation_comic_resolution(t, game_data)
	_test_core_result_compat_and_strip_fields(t)
	_test_modal_four_panel_reveal_and_situation_mode(t)
	_test_mission_screen_clickable_situation_art(t, game_data)
	return true


func _test_manifest_and_asset_library(t: TestContext) -> void:
	var al_script: GDScript = ResourceLoader.load("res://scripts/ui/asset_library.gd") as GDScript
	var methods: Dictionary = {}
	if al_script != null:
		for m: Dictionary in al_script.get_script_method_list():
			methods[str(m.get("name", ""))] = true
	t.expect_true(methods.has("get_comic_panel_rects"), "AssetLibrary exposes get_comic_panel_rects()")
	t.expect_true(methods.has("is_four_panel_comic"), "AssetLibrary exposes is_four_panel_comic()")
	t.expect_true(FileAccess.file_exists("res://assets/comics/comic_manifest.json"), "comic_manifest.json exists")

	if methods.has("get_comic_panel_rects"):
		var rects: Array = al_script.call("get_comic_panel_rects", "res://assets/comics/combat_success.png") as Array
		t.expect_eq(rects.size(), 4, "combat_success.png exposes 4 panel Rect2 quadrants")
		if rects.size() == 4:
			for i: int in range(4):
				var r: Rect2 = rects[i] as Rect2
				t.expect_true(r.size.x > 100.0 and r.size.y > 100.0, "Panel %d rect has valid dimensions" % (i + 1))


func _test_situation_comic_resolution(t: TestContext, game_data: Node) -> void:
	var rs: GDScript = ResourceLoader.load("res://scripts/mission/challenge_comic_resolver.gd") as GDScript
	var methods: Dictionary = {}
	if rs != null:
		for m: Dictionary in rs.get_script_method_list():
			methods[str(m.get("name", ""))] = true
	t.expect_true(methods.has("resolve_situation_comic"), "ChallengeComicResolver exposes resolve_situation_comic()")
	if not methods.has("resolve_situation_comic"):
		return

	var drone: Dictionary = game_data.call("get_challenge", "zippy_ambush_drone") as Dictionary
	var sit_drone: Dictionary = rs.call("resolve_situation_comic", drone, {"failed_attempts": 1}) as Dictionary
	t.expect_eq(str(sit_drone.get("comic_mode", "")), "situation", "Situation comic mode is 'situation'")
	var drone_sit_path: String = str(sit_drone.get("texture_path", ""))
	var expected_matrix: String = "res://assets/comics/challenges/zippy_ambush_drone/situation.png"
	var expected_legacy: String = "res://assets/comics/situations/zippy_ambush_drone.png"
	t.expect_true(
		drone_sit_path == expected_matrix or drone_sit_path == expected_legacy,
		"zippy_ambush_drone resolves to per-challenge situation comic (got %s)" % drone_sit_path
	)
	t.expect_true(bool(sit_drone.get("is_four_panel", false)), "zippy_ambush_drone situation comic flagged four-panel")
	t.expect_true(bool(sit_drone.get("analyzed_bonus_active", false)), "failed_attempts > 0 sets analyzed_bonus_active")
	t.expect_eq(int(sit_drone.get("fail_damage", 0)), int(drone.get("fail_hp_damage", 2)), "fail_damage matches challenge")
	t.expect_false(str(sit_drone.get("burst_key", "")).is_empty(), "situation burst_key non-empty")
	t.expect_false(str(sit_drone.get("caption_key", "")).is_empty(), "situation caption_key non-empty")
	t.expect_true((sit_drone.get("prominent_tags", []) as Array).size() > 0, "prominent_tags passed through")

	# Fallback to tile_<tile_type>.png when challenge has no dedicated situation PNG
	var unknown_guard: Dictionary = {
		"id": "qa_mystery_guard",
		"name": "Mystery Guard",
		"description": "Test fallback.",
		"tile_type": "alien_guard",
		"tier": 1,
		"fail_hp_damage": 3,
		"prominent_tags": ["emp"],
	}
	var sit_fb: Dictionary = rs.call("resolve_situation_comic", unknown_guard, {"failed_attempts": 0}) as Dictionary
	t.expect_eq(
		str(sit_fb.get("texture_path", "")),
		"res://assets/comics/situations/tile_alien_guard.png",
		"Unknown guard falls back to tile_alien_guard.png situation comic"
	)
	t.expect_false(bool(sit_fb.get("analyzed_bonus_active", true)), "failed_attempts == 0 -> analyzed_bonus_active false")

	for ttype: String in ["open_terrain", "alien_guard", "alien_tech", "contact_zone", "loot_cache", "objective"]:
		var d: Dictionary = rs.call("resolve_situation_comic", {"id": "qa_unknown_" + ttype, "tile_type": ttype}, {}) as Dictionary
		t.expect_eq(
			str(d.get("texture_path", "")),
			"res://assets/comics/situations/tile_%s.png" % ttype,
			"Fallback situation comic exists for tile type '%s'" % ttype
		)


func _test_core_result_compat_and_strip_fields(t: TestContext) -> void:
	var rs: GDScript = ResourceLoader.load("res://scripts/mission/challenge_comic_resolver.gd") as GDScript
	var ch: Dictionary = {"id": "unknown_guard", "tile_type": "alien_guard"}
	var sk: Dictionary = {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat", "breach"]}
	var out: Dictionary = {"success": true}
	var desc: Dictionary = rs.call("resolve_panel", ch, sk, out, {"id": "rex", "gender": "m"}) as Dictionary
	t.expect_eq(str(desc.get("panel_id", "")), "combat_success", "panel_id preserved")
	t.expect_eq(str(desc.get("vo_cue_id", "")), "comic_combat_success", "vo_cue_id preserved")
	t.expect_eq(str(desc.get("texture_path", "")), "res://assets/comics/combat_success.png", "texture_path preserved")
	t.expect_eq(str(desc.get("strip_texture_path", "")), "res://assets/comics/combat_success.png", "strip_texture_path exposed")
	t.expect_true(bool(desc.get("is_four_panel", false)), "is_four_panel true for stitched combat_success strip")


func _test_modal_four_panel_reveal_and_situation_mode(t: TestContext) -> void:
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

	var dismissed_count: Array[int] = [0]
	modal.connect("comic_dismissed", func() -> void: dismissed_count[0] += 1)

	# 1. Result mode progressive 4-panel reveal & advance_or_dismiss()
	var rex: Dictionary = {"id": "rex", "name": "Rex", "gender": "m", "role": "assault"}
	var ch: Dictionary = {"id": "unknown_guard", "tile_type": "alien_guard"}
	var sk: Dictionary = {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat", "breach"]}
	var out: Dictionary = {"success": true, "roll": 20, "chance": 85, "xp_gained": 30, "credits_gained": 50}
	var desc: Dictionary = ChallengeComicResolver.resolve_panel(ch, sk, out, rex)
	modal.call("present", desc, rex, ch, out)

	t.expect_true(modal.has_method("get_comic_mode"), "Modal exposes get_comic_mode()")
	t.expect_true(modal.has_method("get_revealed_panel_count"), "Modal exposes get_revealed_panel_count()")
	t.expect_true(modal.has_method("advance_or_dismiss"), "Modal exposes advance_or_dismiss()")
	t.expect_true(modal.has_method("present_situation"), "Modal exposes present_situation()")

	if modal.has_method("advance_or_dismiss") and modal.has_method("get_revealed_panel_count"):
		t.expect_eq(str(modal.call("get_comic_mode")), "result", "Result mode active")
		t.expect_eq(int(modal.call("get_revealed_panel_count")), 1, "Starts at panel 1 revealed")
		modal.call("advance_or_dismiss")
		t.expect_eq(int(modal.call("get_revealed_panel_count")), 4, "First advance snaps to all 4 panels")
		t.expect_true(modal.visible, "Modal stays visible after snapping to 4 panels")
		t.expect_eq(dismissed_count[0], 0, "Not dismissed on reveal snap")
		modal.call("advance_or_dismiss")
		t.expect_false(modal.visible, "Second advance dismisses modal")
		t.expect_eq(dismissed_count[0], 1, "comic_dismissed emitted once")
	else:
		modal.call("dismiss")

	# 2. Situation mode: no VO, hides SkipCheckbox & ReplayVoiceButton
	if modal.has_method("present_situation"):
		if am != null:
			am.call("stop_voice")
			am.call("clear_play_history")
		var sit: Dictionary = {
			"comic_mode": "situation",
			"challenge_id": "zippy_ambush_drone",
			"challenge_name": "Zippy Hover-Drone",
			"challenge_desc": "Test drone.",
			"tile_type": "open_terrain",
			"texture_path": "res://assets/comics/situations/zippy_ambush_drone.png",
			"is_four_panel": true,
			"burst_key": "comic.situation.burst.open_terrain",
			"caption_key": "comic.situation.caption.open_terrain",
			"accent_color": "ko",
			"fail_damage": 2,
			"tier": 1,
			"prominent_tags": ["emp", "snipe"],
			"analyzed_bonus_active": true,
			"failed_attempts": 1,
		}
		modal.call("present_situation", sit)
		t.expect_true(modal.visible, "Situation modal visible")
		t.expect_eq(str(modal.call("get_comic_mode")), "situation", "Situation mode active")
		var skip_cb: CheckBox = modal.call("get_skip_checkbox") as CheckBox
		var replay_btn: Button = modal.call("get_replay_voice_button") as Button
		t.expect_true(skip_cb != null and not skip_cb.visible, "SkipCheckbox hidden in situation mode")
		t.expect_true(replay_btn != null and not replay_btn.visible, "ReplayVoiceButton hidden in situation mode")
		if am != null:
			var saw_vo: bool = false
			for item: Variant in am.get("play_history") as Array:
				if str(item).begins_with("vo:"):
					saw_vo = true
			t.expect_false(saw_vo, "Situation mode triggers zero result VO clips")
		modal.call("dismiss")

	if loc != null:
		loc.call("set_locale", prev_loc)
	if am != null:
		am.call("stop_voice")
		am.call("apply_settings", prev_settings)
	tree.root.remove_child(modal)
	modal.free()


func _test_mission_screen_clickable_situation_art(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var am: Node = tree.root.get_node_or_null("AudioManager")
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "en"
	var prev_settings: Dictionary = (am.call("get_settings") as Dictionary).duplicate(true) if am != null else {}

	var packed: PackedScene = ResourceLoader.load(MISSION_SCENE_PATH) as PackedScene
	if packed == null:
		return
	var mission: Control = packed.instantiate() as Control
	tree.root.add_child(mission)

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sq: Array[Dictionary] = state.prepare_mission_squad(["rex", "nova", "pip"], game_data)
	mission.call("start_mission", state, {"id": "qa_sit", "mission_type": "landed_ufo", "difficulty_tier": "cadet", "max_tier": 2}, sq)

	t.expect_true(mission.has_method("get_situation_expand_button"), "MissionScreen exposes get_situation_expand_button()")
	t.expect_true(mission.has_method("get_comic_modal"), "MissionScreen exposes get_comic_modal()")
	if mission.has_method("get_situation_expand_button") and mission.has_method("get_comic_modal"):
		var board: HexBoard = mission.call("get_hex_board") as HexBoard
		var chosen := Vector2i(-1, -1)
		for ht: HexTile in board.get_all_tiles():
			if ht.state == HexTile.TileState.REVEALED:
				chosen = ht.coords
				break
		t.expect_ne(chosen, Vector2i(-1, -1), "Found a revealed hex to select")
		if chosen != Vector2i(-1, -1):
			mission.call("_on_tile_selected", chosen)

		var btn: Button = mission.call("get_situation_expand_button") as Button
		t.expect_true(btn != null, "Situation expand button exists")
		if btn != null:
			t.expect_ne(btn.mouse_filter, Control.MOUSE_FILTER_IGNORE, "Situation expand button is clickable")
			# Fast Mode must NOT block manual expansion!
			if am != null:
				am.call("set_show_challenge_comics", false)
			var modal: Control = mission.call("get_comic_modal") as Control
			for lc: String in ["default", "en", "cs"]:
				if loc != null:
					loc.call("set_locale", lc)
				btn.pressed.emit()
				t.expect_true(modal.visible, "Manual situation expand opens modal in '%s' even with Skip Comics ON" % lc)
				t.expect_eq(str(modal.call("get_comic_mode")), "situation", "Expanded modal is in 'situation' mode in '%s'" % lc)
				t.expect_false(str(modal.call("get_burst_text")).is_empty(), "Situation burst non-empty in '%s'" % lc)
				t.expect_false(str(modal.call("get_caption_text")).is_empty(), "Situation caption non-empty in '%s'" % lc)
				modal.call("dismiss")
				t.expect_false(modal.visible, "Situation modal dismisses cleanly in '%s'" % lc)

	if loc != null:
		loc.call("set_locale", prev_loc)
	if am != null:
		am.call("stop_voice")
		am.call("apply_settings", prev_settings)
	tree.root.remove_child(mission)
	mission.free()
