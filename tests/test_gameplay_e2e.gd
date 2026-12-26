# res://tests/test_gameplay_e2e.gd
# End-to-end live UI signal test suite for Project Star Squad:
# Start (main.tscn) -> Intercept UFO -> Deploy Squad -> Tactical Action -> Leave Mission (Retreat) -> Return to Base.
# Exercises real Button.pressed / CheckBox.toggled emissions so locked-object signal crashes cannot slip through.
extends RefCounted

const MAIN_SCENE_PATH: String = "res://scenes/main.tscn"
const E2E_SAVE_DIR: String = "user://qa_e2e_saves"


func run(t: TestContext, _game_data: Node) -> bool:
	_cleanup_e2e_saves()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		t.record_failure("scene tree", "MainLoop is not a SceneTree")
		return true

	var main_packed: PackedScene = ResourceLoader.load(MAIN_SCENE_PATH) as PackedScene
	t.expect_true(main_packed != null, "main.tscn loads as PackedScene")
	if main_packed == null:
		return true

	var main_node: Node = main_packed.instantiate()
	main_node.set("save_dir", E2E_SAVE_DIR)
	tree.root.add_child(main_node)

	# 1. Start Game — boots into NewRunScreen, then click Start New Run to launch Geoscape
	var new_run_screen: Control = main_node.get_node_or_null("NewRunScreen") as Control
	var geoscape: Control = main_node.get_node_or_null("GeoscapeScreen") as Control
	var mission: Control = main_node.get_node_or_null("MissionScreen") as Control
	t.expect_true(new_run_screen != null, "Main hosts NewRunScreen")
	t.expect_true(geoscape != null, "Main hosts GeoscapeScreen")
	t.expect_true(mission != null, "Main hosts MissionScreen")
	if new_run_screen == null or geoscape == null or mission == null:
		_cleanup_node(tree, main_node)
		_cleanup_e2e_saves()
		return true

	t.expect_true(new_run_screen.visible, "Game starts with NewRunScreen visible")
	t.expect_false(geoscape.visible, "Game starts with GeoscapeScreen hidden behind menu")
	t.expect_false(mission.visible, "Game starts with MissionScreen hidden")

	var start_btn: Button = new_run_screen.call("get_start_new_run_button") as Button
	t.expect_true(start_btn != null, "NewRunScreen provides Start New Run button")
	if start_btn != null:
		start_btn.pressed.emit()

	t.expect_true(geoscape.visible, "Clicking Start New Run shows GeoscapeScreen")
	t.expect_false(new_run_screen.visible, "Clicking Start New Run hides NewRunScreen")
	t.expect_false(mission.visible, "MissionScreen stays hidden after Start New Run")

	# Dismiss first-run TutorialOverlay via Skip All Tips so E2E verifies overlay + runs unobstructed
	var tut_overlay: Control = main_node.get_node_or_null("TutorialOverlay") as Control
	if tut_overlay != null and tut_overlay.visible:
		t.expect_true(tut_overlay.visible, "First-run TutorialOverlay opens on entering Geoscape")
		var skip_tut_btn: Button = tut_overlay.call("get_skip_button") as Button
		skip_tut_btn.pressed.emit()
		t.expect_false(tut_overlay.visible, "Skip All Tips dismisses TutorialOverlay cleanly")

	var run_state: RunState = main_node.get("_run_state") as RunState
	var sim: GeoscapeSim = main_node.get("_sim") as GeoscapeSim
	t.expect_true(run_state != null and sim != null, "Main initializes RunState and GeoscapeSim")
	if run_state == null or sim == null:
		_cleanup_node(tree, main_node)
		return true

	sim.auto_spawning_enabled = false
	t.expect_eq(run_state.ufos.size(), 1, "Start spawns 1 starter UFO")
	t.expect_true(bool(run_state.ufos[0].get("detected", false)), "Starter UFO is detected by HQ radar")

	var earth_map: Control = geoscape.get_node("OuterMargin/RootVBox/MainHBox/CenterVBox/MapPanel/MapMargin/EarthMap") as Control
	var inspector: VBoxContainer = geoscape.get_node("OuterMargin/RootVBox/MainHBox/RightPanel/RightMargin/RightScroll/InspectorVBox") as VBoxContainer
	var intercept_modal: Control = geoscape.get_node("InterceptionModal") as Control

	# 2. Fighter Interception UI Button Loop (via UfoDispatchModal)
	var starter_ufo_id: String = str(run_state.ufos[0]["id"])
	earth_map.emit_signal("ufo_selected", starter_ufo_id)

	var dispatch_modal: Control = geoscape.get_node("UfoDispatchModal") as Control
	var intercept_ufo_btn: Button = _find_primary_inspector_button(inspector)
	t.expect_true(intercept_ufo_btn != null and not intercept_ufo_btn.disabled, "Intercept UFO button is present and enabled")
	if intercept_ufo_btn != null and not intercept_ufo_btn.disabled:
		intercept_ufo_btn.pressed.emit()
		t.expect_true(dispatch_modal.visible, "UfoDispatchModal opens on Intercept UFO click")
		var launch_btn: Button = dispatch_modal.call("get_launch_button") as Button
		t.expect_true(launch_btn != null and not launch_btn.disabled, "UfoDispatchModal Launch Interceptors button is enabled")
		if launch_btn != null and not launch_btn.disabled:
			launch_btn.pressed.emit()
		t.expect_false(dispatch_modal.visible, "UfoDispatchModal closes after launching interceptors")

		for _step: int in range(40):
			if intercept_modal.visible:
				break
			geoscape._process(0.5)

		t.expect_true(intercept_modal.visible, "InterceptionModal opens on fighter-UFO contact")
		if intercept_modal.visible:
			var skills_vbox: VBoxContainer = intercept_modal.get_node("CenterContainer/ModalPanel/ModalMargin/ModalVBox/SkillsVBox") as VBoxContainer
			var skill_btn: Button = _find_first_enabled_button(skills_vbox)
			t.expect_true(skill_btn != null, "InterceptionModal has at least 1 enabled pilot skill button")
			if skill_btn != null:
				skill_btn.pressed.emit()
				var result_panel: Control = intercept_modal.get_node("CenterContainer/ModalPanel/ModalMargin/ModalVBox/ResultPanel") as Control
				var close_btn: Button = intercept_modal.get_node("CenterContainer/ModalPanel/ModalMargin/ModalVBox/FooterHBox/CloseButton") as Button
				t.expect_true(result_panel.visible, "InterceptionModal shows ResultPanel after skill click")
				t.expect_true(close_btn.visible, "InterceptionModal shows CloseButton after skill click")
				close_btn.pressed.emit()
				t.expect_false(intercept_modal.visible, "InterceptionModal closes on CloseButton click")

	# 3. Deploy Squad to UFO Mission Site via Real UI Signals (reproduces locked-object bug)
	if run_state.mission_sites.is_empty():
		run_state.ufos.clear()
		sim.spawn_ufo("harvest", 1, Vector2(0.51, 0.29), Vector2(0.52, 0.29))
		sim.refresh_radar_detections()
		geoscape.call("set_speed", GeoscapeSim.Speed.FAST)
		for _step2: int in range(10):
			if not run_state.mission_sites.is_empty():
				break
			geoscape._process(0.5)

	t.expect_true(run_state.mission_sites.size() >= 1, "At least 1 UFO mission site is available for squad deployment")
	if run_state.mission_sites.is_empty():
		_cleanup_node(tree, main_node)
		return true

	var site_id: String = str(run_state.mission_sites[0]["id"])
	earth_map.emit_signal("mission_site_selected", site_id)

	var checkboxes: Array[CheckBox] = _collect_checkboxes(inspector)
	t.expect_eq(checkboxes.size(), 3, "Site inspector shows 3 active soldier CheckBoxes")
	if checkboxes.size() == 3:
		# Uncheck 3rd soldier to exercise _on_squad_checkbox_toggled -> rebuild
		checkboxes[2].button_pressed = false
		var checkboxes_after_off: Array[CheckBox] = _collect_checkboxes(inspector)
		t.expect_eq(checkboxes_after_off.size(), 3, "Site inspector still renders 3 CheckBoxes after uncheck")
		if checkboxes_after_off.size() == 3:
			t.expect_false(checkboxes_after_off[2].button_pressed, "3rd soldier stays unchecked after manual toggle off")
			# Re-check 3rd soldier
			checkboxes_after_off[2].button_pressed = true
			var checkboxes_after_on: Array[CheckBox] = _collect_checkboxes(inspector)
			if checkboxes_after_on.size() == 3:
				t.expect_true(checkboxes_after_on[2].button_pressed, "3rd soldier re-checks cleanly via UI signal")

	var deploy_btn: Button = _find_primary_inspector_button(inspector)
	t.expect_true(deploy_btn != null and not deploy_btn.disabled, "Launch Transport button is present and enabled")
	if deploy_btn != null and not deploy_btn.disabled:
		deploy_btn.pressed.emit()

	t.expect_eq(str(run_state.transports[0].get("status", "")), "in_flight", "Transport enters 'in_flight' after Launch Transport click")

	# 4. Arrive at Mission, Interact with Tactical Grid & Leave Mission (Retreat)
	for _step3: int in range(60):
		if mission.visible:
			break
		geoscape._process(0.5)

	t.expect_true(mission.visible, "MissionScreen becomes visible on transport arrival")
	t.expect_false(geoscape.visible, "GeoscapeScreen hides while tactical mission is active")
	if not mission.visible:
		_cleanup_node(tree, main_node)
		return true

	# Regression check: MissionScreen & MarginContainer must stay strictly on-screen (never shifted negative by ScreenShaker)
	var mission_margin: MarginContainer = mission.get_node("MarginContainer") as MarginContainer
	var shaker: ScreenShaker = mission.get_node("ScreenShaker") as ScreenShaker
	t.expect_eq(shaker.base_position, Vector2.ZERO, "ScreenShaker base_position is Vector2.ZERO (not negative pre-layout offset)")
	t.expect_eq(mission_margin.position, Vector2.ZERO, "MissionScreen MarginContainer.position is Vector2.ZERO")
	t.expect_true(mission_margin.get_combined_minimum_size().y <= 1080.0, "MissionScreen MarginContainer min height fits inside 1080p")
	t.expect_true(mission_margin.size.y <= mission.size.y + 1.0, "MissionScreen MarginContainer height does not overflow MissionScreen")

	var hex_board_check: HexBoard = mission.call("get_hex_board") as HexBoard
	t.expect_true(hex_board_check.size.y <= mission.size.y + 1.0, "HexBoard height does not overflow MissionScreen")
	var all_hexes: Array[HexTile] = hex_board_check.get_all_tiles()
	t.expect_eq(all_hexes.size(), 25, "HexBoard renders all 25 hex tiles")
	var all_on_screen: bool = true
	for htile: HexTile in all_hexes:
		var hc: Vector2 = hex_board_check.get_tile_global_center(htile.coords)
		if hc.x <= 0.0 or hc.y <= 0.0 or hc.x >= 1920.0 or hc.y >= 1080.0:
			all_on_screen = false
	t.expect_true(all_on_screen, "All HexTile centers render strictly inside 1920x1080 viewport")

	var squad_skills_container: VBoxContainer = mission.get_node("MarginContainer/RootVBox/ContentHBox/RightPanel/RightMargin/RightVBox/SquadSkillsScroll/SquadSkillsContainer") as VBoxContainer
	t.expect_eq(squad_skills_container.get_child_count(), 3, "MissionScreen renders all 3 soldier skill cards simultaneously")

	var hex_board: HexBoard = mission.call("get_hex_board") as HexBoard
	var revealed_tile: HexTile = hex_board.find_first_revealed_tile()
	t.expect_true(revealed_tile != null, "MissionScreen has at least 1 revealed clickable HexTile")
	if revealed_tile != null:
		revealed_tile.tile_selected.emit(revealed_tile.coords)

	var soldier0_btns: Array = mission.call("get_soldier_skill_buttons", 0) as Array
	t.expect_true(soldier0_btns.size() > 0, "Clicking revealed tile enables soldier inline skill buttons")
	var mission_skill_btn: Button = null
	for raw_b: Variant in soldier0_btns:
		var sb: Button = raw_b as Button
		if sb != null and not sb.disabled:
			mission_skill_btn = sb
			break
	t.expect_true(mission_skill_btn != null, "At least 1 tactical skill button is enabled")
	if mission_skill_btn != null:
		mission_skill_btn.pressed.emit()

	# Leave mission via Retreat button (if not already ended on a 1-tile miracle—Retreat only when active)
	var post_mission: PostMissionScreen = mission.get_node("PostMissionScreen") as PostMissionScreen
	var retreat_btn: Button = mission.get_node("MarginContainer/RootVBox/TopBar/TopBarMargin/TopBarHBox/RetreatButton") as Button
	if not post_mission.visible:
		retreat_btn.pressed.emit()

	# 5. Post-Mission Debrief & Return to Base
	t.expect_true(post_mission.visible, "PostMissionScreen becomes visible after Retreat")
	t.expect_eq(
		int(post_mission.get_displayed_summary().get("outcome", -1)),
		MissionSummary.Outcome.RETREAT,
		"PostMissionScreen records Outcome.RETREAT when leaving mission"
	)

	var continue_btn: Button = post_mission.get_node("OuterMargin/ModalPanel/ModalMargin/ModalVBox/FooterHBox/ContinueButton") as Button
	continue_btn.pressed.emit()

	t.expect_false(post_mission.visible, "PostMissionScreen hides after Continue to Base")
	t.expect_false(mission.visible, "MissionScreen hides after Continue to Base")
	t.expect_true(geoscape.visible, "GeoscapeScreen becomes visible again after returning from mission")
	t.expect_true(run_state.mission_sites.is_empty(), "Mission site is removed after debrief return")
	t.expect_eq(str(run_state.transports[0].get("status", "")), "ready", "Transport returns to 'ready' after debrief return")

	_cleanup_node(tree, main_node)
	return true


func _find_primary_inspector_button(inspector: VBoxContainer) -> Button:
	var last_btn: Button = null
	for child: Node in inspector.get_children():
		if child is HSeparator:
			break
		if child is Button and not (child is CheckBox):
			last_btn = child as Button
	return last_btn


func _collect_checkboxes(container: Node) -> Array[CheckBox]:
	var found: Array[CheckBox] = []
	for child: Node in container.get_children():
		if child is HSeparator:
			break
		if child is CheckBox:
			found.append(child as CheckBox)
	return found


func _find_first_enabled_button(container: Node) -> Button:
	for child: Node in container.get_children():
		if child is Button:
			var b: Button = child as Button
			if not b.disabled:
				return b
	return null


func _cleanup_node(tree: SceneTree, node: Node) -> void:
	if node != null:
		if node.get_parent() == tree.root:
			tree.root.remove_child(node)
		node.queue_free()
	_cleanup_e2e_saves()


func _cleanup_e2e_saves() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(E2E_SAVE_DIR)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fname: String = d.get_next()
		while fname != "":
			if not d.current_is_dir():
				DirAccess.remove_absolute(abs_dir.path_join(fname))
			fname = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)
