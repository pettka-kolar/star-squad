# res://tests/test_ux_phase3_screens.gd
# Test-first QA suite for UX Overhaul Phase 3 (Final Phase):
#   A. ManufacturingScreen + NewProductionModal
#   B. ResearchScreen + NewResearchModal (zero-spoiler hidden techs)
#   C. BaseBuildingScreen
#   D. EncyclopediaBuilder + EncyclopediaScreen (zero-spoiler rule)
#   E. GeoscapeScreen 6-screen direct Command Dock
extends RefCounted

const ENCYC_BUILDER_PATH: String = "res://scripts/base/encyclopedia_builder.gd"
const MFG_SCENE_PATH: String = "res://scenes/base/manufacturing_screen.tscn"
const NEW_PROD_SCENE_PATH: String = "res://scenes/base/new_production_modal.tscn"
const RES_SCENE_PATH: String = "res://scenes/base/research_screen.tscn"
const NEW_RES_SCENE_PATH: String = "res://scenes/base/new_research_modal.tscn"
const BLD_SCENE_PATH: String = "res://scenes/base/base_building_screen.tscn"
const ENCYC_SCENE_PATH: String = "res://scenes/base/encyclopedia_screen.tscn"
const GEOSCAPE_SCENE_PATH: String = "res://scenes/geoscape/geoscape_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	t.expect_true(ResourceLoader.exists(ENCYC_BUILDER_PATH), "EncyclopediaBuilder script exists")
	t.expect_true(ResourceLoader.exists(MFG_SCENE_PATH), "ManufacturingScreen scene exists")
	t.expect_true(ResourceLoader.exists(NEW_PROD_SCENE_PATH), "NewProductionModal scene exists")
	t.expect_true(ResourceLoader.exists(RES_SCENE_PATH), "ResearchScreen scene exists")
	t.expect_true(ResourceLoader.exists(NEW_RES_SCENE_PATH), "NewResearchModal scene exists")
	t.expect_true(ResourceLoader.exists(BLD_SCENE_PATH), "BaseBuildingScreen scene exists")
	t.expect_true(ResourceLoader.exists(ENCYC_SCENE_PATH), "EncyclopediaScreen scene exists")

	if ResourceLoader.exists(ENCYC_BUILDER_PATH):
		_test_encyclopedia_builder(t, game_data)
	if ResourceLoader.exists(MFG_SCENE_PATH) and ResourceLoader.exists(NEW_PROD_SCENE_PATH):
		_test_manufacturing_screen(t, game_data)
	if ResourceLoader.exists(RES_SCENE_PATH) and ResourceLoader.exists(NEW_RES_SCENE_PATH):
		_test_research_screen(t, game_data)
	if ResourceLoader.exists(BLD_SCENE_PATH):
		_test_base_building_screen(t, game_data)
	if ResourceLoader.exists(ENCYC_SCENE_PATH):
		_test_encyclopedia_screen(t, game_data)
		_test_encyclopedia_dedicated_images(t, game_data)
	_test_geoscape_command_dock(t, game_data)
	_test_bugfix_localization_and_unified_nav(t, game_data)
	_test_all_screens_buttons_non_shifting(t, game_data)
	return true


func _test_encyclopedia_builder(t: TestContext, game_data: Node) -> void:
	var builder_script: GDScript = ResourceLoader.load(ENCYC_BUILDER_PATH) as GDScript
	t.expect_true(builder_script != null, "EncyclopediaBuilder loads cleanly")
	if builder_script == null:
		return
	var builder: RefCounted = builder_script.new(game_data)
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)

	for cat: String in ["equipment", "technologies", "buildings", "interceptors"]:
		var items: Array = builder.call("build_entries", cat, state) as Array
		t.expect_true(items.size() > 0, "EncyclopediaBuilder returns entries for category '%s'" % cat)

	# Zero-spoiler check: hidden techs stay masked on fresh run
	var techs_fresh: Array = builder.call("build_entries", "technologies", state) as Array
	t.expect_false(_has_entry_id(techs_fresh, "alien_linguistics"), "Fresh run hides alien_linguistics")
	t.expect_false(_has_entry_id(techs_fresh, "galactic_cultural_exchange"), "Fresh run hides galactic_cultural_exchange")
	t.expect_true(int(builder.call("get_classified_tech_count", state)) >= 2, "Classified tech count >= 2 on fresh run")

	state.obtained_alien_tech_ids.append("alien_comm_badge")
	var techs_badge: Array = builder.call("build_entries", "technologies", state) as Array
	t.expect_true(_has_entry_id(techs_badge, "alien_linguistics"), "alien_linguistics revealed after alien_comm_badge")
	t.expect_false(_has_entry_id(techs_badge, "galactic_cultural_exchange"), "galactic_cultural_exchange stays hidden before prerequisite")

	state.researched_tech_ids.append("alien_linguistics")
	var techs_ling: Array = builder.call("build_entries", "technologies", state) as Array
	t.expect_false(_has_entry_id(techs_ling, "galactic_cultural_exchange"), "galactic_cultural_exchange stays hidden until alien_star_map obtained")

	state.obtained_alien_tech_ids.append("alien_star_map")
	var techs_dipl: Array = builder.call("build_entries", "technologies", state) as Array
	t.expect_true(_has_entry_id(techs_dipl, "galactic_cultural_exchange"), "galactic_cultural_exchange revealed after alien_linguistics + alien_star_map")


func _test_manufacturing_screen(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.credits = 500
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	var packed: PackedScene = ResourceLoader.load(MFG_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "manufacturing_screen.tscn loads")
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	screen.call("open_new_production_modal")
	var modal: Control = screen.call("get_new_production_modal") as Control
	t.expect_true(modal != null and modal.visible, "NewProductionModal opens")
	if modal != null:
		modal.call("select_category", "material")
		modal.call("select_blueprint", "synth_steelite")
		var start_btn: Button = modal.call("get_start_button") as Button
		t.expect_true(start_btn != null and not start_btn.disabled, "Start Production enabled for synth_steelite")
		if start_btn != null:
			start_btn.pressed.emit()
		t.expect_false(modal.visible, "NewProductionModal closes on start")
		t.expect_eq(state.manufacturing_queue.size(), 1, "Production order added to queue")
		t.expect_true(state.credits < 500, "Production deducts Credits upfront")

		if not state.manufacturing_queue.is_empty():
			var oid: String = str(state.manufacturing_queue[0]["order_id"])
			var cres: Dictionary = ops.cancel_manufacturing(state, oid)
			t.expect_true(bool(cres.get("ok", false)), "Cancel order refunds cleanly")
			t.expect_eq(state.manufacturing_queue.size(), 0, "Queue empty after cancel")
			t.expect_eq(state.credits, 500, "Credits fully refunded on cancel")

	for loc_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", loc_code)
		t.expect_false(str(screen.call("get_header_title_text")).is_empty(), "ManufacturingScreen header non-empty in " + loc_code)

	if loc != null:
		loc.call("set_locale", prev_loc)
	tree.root.remove_child(screen)
	screen.free()


func _test_research_screen(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	var packed: PackedScene = ResourceLoader.load(RES_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "research_screen.tscn loads")
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	screen.call("open_new_research_modal")
	var modal: Control = screen.call("get_new_research_modal") as Control
	t.expect_true(modal != null and modal.visible, "NewResearchModal opens")
	if modal != null:
		var avail: Array = modal.call("get_available_tech_ids") as Array
		t.expect_false(avail.has("alien_linguistics"), "NewResearchModal hides alien_linguistics before prereq")
		t.expect_true(avail.has("terran_field_gadgets"), "NewResearchModal lists terran_field_gadgets")
		modal.call("select_tech", "terran_field_gadgets")
		var start_btn: Button = modal.call("get_start_button") as Button
		t.expect_true(start_btn != null and not start_btn.disabled, "Start Research enabled for terran_field_gadgets")
		if start_btn != null:
			start_btn.pressed.emit()
		t.expect_false(modal.visible, "NewResearchModal closes on start")
		t.expect_has_key(state.active_research, "terran_field_gadgets", "terran_field_gadgets added to active_research")
		t.expect_true(int((state.active_research.get("terran_field_gadgets", {}) as Dictionary).get("scientists", 0)) >= 1, "At least 1 scientist assigned")

	for loc_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", loc_code)
		t.expect_false(str(screen.call("get_header_title_text")).is_empty(), "ResearchScreen header non-empty in " + loc_code)

	if loc != null:
		loc.call("set_locale", prev_loc)
	tree.root.remove_child(screen)
	screen.free()


func _test_base_building_screen(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.credits = 1000
	state.resources["steelite"] = 20
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	var packed: PackedScene = ResourceLoader.load(BLD_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "base_building_screen.tscn loads")
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	var build_med_btn: Button = screen.call("get_construct_button", "medbay") as Button
	t.expect_true(build_med_btn != null and not build_med_btn.disabled, "Construct Medbay button enabled")
	if build_med_btn != null:
		build_med_btn.pressed.emit()
		var hq_q: Array = state.get_base("base_hq").get("facility_queue", []) as Array
		t.expect_eq(hq_q.size(), 1, "Constructing Medbay adds entry to facility_queue")

	for loc_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", loc_code)
		t.expect_false(str(screen.call("get_header_title_text")).is_empty(), "BaseBuildingScreen header non-empty in " + loc_code)

	if loc != null:
		loc.call("set_locale", prev_loc)
	tree.root.remove_child(screen)
	screen.free()


func _test_encyclopedia_screen(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var tm: Node = tree.root.get_node_or_null("TooltipManager")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	var packed: PackedScene = ResourceLoader.load(ENCYC_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "encyclopedia_screen.tscn loads")
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	for loc_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", loc_code)
		for cat: String in ["equipment", "technologies", "buildings", "interceptors"]:
			screen.call("select_category", cat)
		t.expect_false(str(screen.call("get_header_title_text")).is_empty(), "EncyclopediaScreen header non-empty in " + loc_code)

	if tm != null and tm.has_method("set_shift_expanded"):
		tm.call("show_tooltip", {"title": "Test", "summary": "Short", "details": "Formula"}, Vector2(200.0, 200.0))
		tm.call("set_shift_expanded", true)
		t.expect_true(bool(tm.call("is_expanded")), "TooltipManager Shift-expands on EncyclopediaScreen")
		tm.call("set_shift_expanded", false)
		tm.call("hide_tooltip")

	if loc != null:
		loc.call("set_locale", prev_loc)
	tree.root.remove_child(screen)
	screen.free()


func _test_encyclopedia_dedicated_images(t: TestContext, game_data: Node) -> void:
	var al_script: GDScript = ResourceLoader.load("res://scripts/ui/asset_library.gd") as GDScript
	var method_names: Dictionary = {}
	if al_script != null:
		for m: Dictionary in al_script.get_script_method_list():
			method_names[str(m.get("name", ""))] = true
	var has_tech_fn: bool = method_names.has("get_technology_icon")
	var has_bld_fn: bool = method_names.has("get_building_icon")
	t.expect_true(has_tech_fn, "AssetLibrary exposes get_technology_icon()")
	t.expect_true(has_bld_fn, "AssetLibrary exposes get_building_icon()")

	var plasma_fallback: Texture2D = AssetLibrary.get_resource_icon("plasma_core")
	var steel_fallback: Texture2D = AssetLibrary.get_resource_icon("steelite")

	var tech_map: Dictionary = game_data.get("technologies_by_id") as Dictionary
	var tech_ids: Array = tech_map.keys()
	tech_ids.sort()
	for raw_tid: Variant in tech_ids:
		var tid: String = str(raw_tid)
		var t_path: String = "res://assets/icons/tech/%s.png" % tid
		t.expect_true(ResourceLoader.exists(t_path), "Tech icon exists: %s" % t_path)
		if has_tech_fn:
			var t_tex: Texture2D = al_script.call("get_technology_icon", tid) as Texture2D
			t.expect_true(t_tex != null and t_tex != plasma_fallback, "Tech '%s' loads dedicated icon distinct from plasma_core" % tid)

	for fid: String in EncyclopediaBuilder.ALL_BUILDING_IDS:
		var b_path: String = "res://assets/icons/buildings/%s.png" % fid
		t.expect_true(ResourceLoader.exists(b_path), "Building icon exists: %s" % b_path)
		if has_bld_fn:
			var b_tex: Texture2D = al_script.call("get_building_icon", fid) as Texture2D
			t.expect_true(b_tex != null and b_tex != steel_fallback, "Building '%s' loads dedicated icon distinct from steelite" % fid)

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var alien_items: Dictionary = game_data.get("alien_tech_by_id") as Dictionary
	for raw_aid: Variant in alien_items:
		state.obtained_alien_tech_ids.append(str(raw_aid))
	for raw_tid2: Variant in tech_ids:
		state.researched_tech_ids.append(str(raw_tid2))

	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)
	var builder := EncyclopediaBuilder.new(game_data)
	var packed: PackedScene = ResourceLoader.load(ENCYC_SCENE_PATH) as PackedScene
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")
	t.expect_true(screen.has_method("get_current_entry_icon"), "EncyclopediaScreen exposes get_current_entry_icon()")
	if screen.has_method("get_current_entry_icon"):
		for cat: String in EncyclopediaBuilder.CATEGORIES:
			screen.call("select_category", cat)
			var entries: Array[Dictionary] = builder.build_entries(cat, state)
			for e: Dictionary in entries:
				var eid: String = str(e.get("id", ""))
				screen.call("select_entry", eid)
				var tex: Texture2D = screen.call("get_current_entry_icon") as Texture2D
				t.expect_true(tex != null, "Encyclopedia entry '%s/%s' renders non-null icon" % [cat, eid])
				if cat == "technologies":
					t.expect_true(tex != plasma_fallback, "Encyclopedia tech '%s' does not use generic plasma_core fallback" % eid)
				elif cat == "buildings":
					t.expect_true(tex != steel_fallback, "Encyclopedia building '%s' does not use generic steelite fallback" % eid)
	tree.root.remove_child(screen)
	screen.free()


func _test_geoscape_command_dock(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var packed: PackedScene = ResourceLoader.load(GEOSCAPE_SCENE_PATH) as PackedScene
	if packed == null:
		return
	var geo: Control = packed.instantiate() as Control
	tree.root.add_child(geo)
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data)
	geo.call("setup_geoscape", state, sim)

	t.expect_true(geo.has_method("get_dock_button"), "GeoscapeScreen exposes get_dock_button()")
	t.expect_true(geo.has_signal("open_management_screen_requested"), "GeoscapeScreen exposes open_management_screen_requested signal")
	if geo.has_method("get_dock_button") and geo.has_signal("open_management_screen_requested"):
		var got_screens: Array[String] = []
		geo.connect("open_management_screen_requested", func(sid: String, _bid: String) -> void:
			got_screens.append(sid)
		)
		var got_opt: Array[bool] = [false]
		geo.connect("options_requested", func() -> void: got_opt[0] = true)

		for sid: String in ["soldiers", "interceptors", "manufacturing", "research", "buildings", "encyclopedia"]:
			var btn: Button = geo.call("get_dock_button", sid) as Button
			t.expect_true(btn != null and not btn.disabled, "Globe Command Dock button '%s' present and enabled" % sid)
			if btn != null:
				btn.pressed.emit()
		t.expect_eq(got_screens.size(), 6, "All 6 dock buttons emit open_management_screen_requested")

		var opt_btn: Button = geo.call("get_dock_button", "options") as Button
		t.expect_true(opt_btn != null, "Globe Command Dock exposes Options button")
		if opt_btn != null:
			opt_btn.pressed.emit()
		t.expect_true(bool(got_opt[0]), "Globe Command Dock Options button emits options_requested")

	tree.root.remove_child(geo)
	geo.free()


func _has_entry_id(items: Array, target_id: String) -> bool:
	for raw: Variant in items:
		if str((raw as Dictionary).get("id", "")) == target_id:
			return true
	return false


func _collect_bad_loc_texts(node: Node, bad_tokens: Array[String], out: Array[String]) -> void:
	if node is Label:
		var ltxt: String = (node as Label).text
		if ltxt.contains("{") or ltxt.contains("}"):
			out.append("Label '%s': '%s'" % [node.name, ltxt])
		else:
			for tok: String in bad_tokens:
				if ltxt.contains(tok):
					out.append("Label '%s': '%s'" % [node.name, ltxt])
					break
	elif node is Button:
		var btxt: String = (node as Button).text
		if btxt.contains("{") or btxt.contains("}"):
			out.append("Button '%s': '%s'" % [node.name, btxt])
		else:
			for tok: String in bad_tokens:
				if btxt.contains(tok):
					out.append("Button '%s': '%s'" % [node.name, btxt])
					break
	for child: Node in node.get_children():
		_collect_bad_loc_texts(child, bad_tokens, out)


func _test_bugfix_localization_and_unified_nav(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var bad_tokens: Array[String] = [
		"base.button.",
		"soldiers.button.",
		"base.skill_status.",
		"soldiers.skill_badge.",
		"term.attr.",
		"term.pilot_attr.",
		"geoscape.pilot_attr.",
		"geoscape.craft_status.",
		"geoscape.facility.",
	]

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.credits = 1000
	state.resources["steelite"] = 20
	if not state.soldiers.is_empty():
		var rex: Dictionary = state.soldiers[0]
		rex["xp"] = 200
		# Equip a consumable skill with 0 stock so status badge renders
		var eq: Array = rex.get("equipped_skills", []) as Array
		if not eq.has("plasma_grenade"):
			eq.append("plasma_grenade")
			rex["equipped_skills"] = eq
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)
	if not state.fighters.is_empty():
		roster.assign_pilot_to_fighter(state, state.fighters[0], "vega")

	# 1. SoldiersScreen localization across default/en/cs
	var s_packed: PackedScene = ResourceLoader.load("res://scenes/base/soldiers_screen.tscn") as PackedScene
	if s_packed != null:
		var s_screen: Control = s_packed.instantiate() as Control
		tree.root.add_child(s_screen)
		s_screen.call("setup_screen", state, ops, roster, "base_hq")
		for loc_code: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", loc_code)
			var s_bad: Array[String] = []
			_collect_bad_loc_texts(s_screen, bad_tokens, s_bad)
			t.expect_eq(s_bad.size(), 0, "SoldiersScreen has zero missing/unformatted loc strings in '%s' (found: %s)" % [loc_code, "; ".join(s_bad)])
		tree.root.remove_child(s_screen)
		s_screen.free()

	# 2. InterceptorsScreen localization across default/en/cs
	var i_packed: PackedScene = ResourceLoader.load("res://scenes/base/interceptors_screen.tscn") as PackedScene
	if i_packed != null:
		var i_screen: Control = i_packed.instantiate() as Control
		tree.root.add_child(i_screen)
		i_screen.call("setup_screen", state, ops, roster, "base_hq")
		for loc_code: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", loc_code)
			var i_bad: Array[String] = []
			_collect_bad_loc_texts(i_screen, bad_tokens, i_bad)
			t.expect_eq(i_bad.size(), 0, "InterceptorsScreen has zero missing/unformatted loc strings in '%s' (found: %s)" % [loc_code, "; ".join(i_bad)])
		tree.root.remove_child(i_screen)
		i_screen.free()

	# 3. BaseBuildingScreen localization across default/en/cs
	var b_packed: PackedScene = ResourceLoader.load(BLD_SCENE_PATH) as PackedScene
	if b_packed != null:
		var b_screen: Control = b_packed.instantiate() as Control
		tree.root.add_child(b_screen)
		b_screen.call("setup_screen", state, ops, roster, "base_hq")
		for loc_code: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", loc_code)
			var b_bad: Array[String] = []
			_collect_bad_loc_texts(b_screen, bad_tokens, b_bad)
			t.expect_eq(b_bad.size(), 0, "BaseBuildingScreen has zero missing/unformatted loc strings in '%s' (found: %s)" % [loc_code, "; ".join(b_bad)])
		tree.root.remove_child(b_screen)
		b_screen.free()

	# 4. EncyclopediaScreen (buildings) localization across default/en/cs
	var e_packed: PackedScene = ResourceLoader.load(ENCYC_SCENE_PATH) as PackedScene
	if e_packed != null:
		var e_screen: Control = e_packed.instantiate() as Control
		tree.root.add_child(e_screen)
		e_screen.call("setup_screen", state, ops, roster, "base_hq")
		e_screen.call("select_category", "buildings")
		for loc_code: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", loc_code)
			var e_bad: Array[String] = []
			_collect_bad_loc_texts(e_screen, bad_tokens, e_bad)
			t.expect_eq(e_bad.size(), 0, "EncyclopediaScreen(buildings) has zero missing/unformatted loc strings in '%s' (found: %s)" % [loc_code, "; ".join(e_bad)])
		tree.root.remove_child(e_screen)
		e_screen.free()

	# 5. Unified ManagementNavBar & GeoscapeScreen dock buttons + non-shifting highlights
	var nav_packed: PackedScene = ResourceLoader.load("res://scenes/ui/management_nav_bar.tscn") as PackedScene
	var geo_packed: PackedScene = ResourceLoader.load(GEOSCAPE_SCENE_PATH) as PackedScene
	if nav_packed != null and geo_packed != null:
		var nav: Control = nav_packed.instantiate() as Control
		var geo: Control = geo_packed.instantiate() as Control
		tree.root.add_child(nav)
		tree.root.add_child(geo)
		if loc != null:
			loc.call("set_locale", "en")
		var sim := GeoscapeSim.new(state, game_data)
		nav.call("setup", state, "soldiers", "base_hq")
		geo.call("setup_geoscape", state, sim)

		t.expect_true(nav.has_method("get_nav_button"), "ManagementNavBar exposes get_nav_button()")
		if nav.has_method("get_nav_button"):
			for sid: String in ["soldiers", "interceptors", "manufacturing", "research", "buildings", "encyclopedia"]:
				var nbtn: Button = nav.call("get_nav_button", sid) as Button
				var gbtn: Button = geo.call("get_dock_button", sid) as Button
				t.expect_true(nbtn != null and gbtn != null, "Both ManagementNavBar and GeoscapeScreen expose '%s' button" % sid)
				if nbtn == null or gbtn == null:
					continue
				t.expect_eq(nbtn.text, gbtn.text, "Unified label matches between ManagementNavBar and GeoscapeScreen for '%s'" % sid)
				t.expect_true(nbtn.custom_minimum_size.x >= 120.0, "ManagementNavBar '%s' min width >= 120 (got %.0f)" % [sid, nbtn.custom_minimum_size.x])
				t.expect_true(gbtn.custom_minimum_size.x >= 120.0, "GeoscapeScreen dock '%s' min width >= 120 (got %.0f)" % [sid, gbtn.custom_minimum_size.x])
				for pair: Array in [["NavBar", nbtn], ["GeoDock", gbtn]]:
					var tag: String = str(pair[0])
					var btn: Button = pair[1] as Button
					var sb_n: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
					var sb_h: StyleBoxFlat = btn.get_theme_stylebox("hover") as StyleBoxFlat
					var sb_p: StyleBoxFlat = btn.get_theme_stylebox("pressed") as StyleBoxFlat
					var sb_f: StyleBoxFlat = btn.get_theme_stylebox("focus") as StyleBoxFlat
					t.expect_true(sb_n != null and sb_h != null and sb_p != null and sb_f != null, "%s '%s' has StyleBoxFlat overrides for normal/hover/pressed/focus" % [tag, sid])
					if sb_n != null and sb_h != null:
						t.expect_true(sb_n.content_margin_left >= 12.0 and sb_n.content_margin_right >= 12.0, "%s '%s' normal has >=12px horizontal content margin" % [tag, sid])
						t.expect_eq(sb_n.content_margin_left, sb_h.content_margin_left, "%s '%s' normal/hover left margin match (no shift)" % [tag, sid])
						t.expect_eq(sb_n.content_margin_right, sb_h.content_margin_right, "%s '%s' normal/hover right margin match (no shift)" % [tag, sid])
						t.expect_eq(sb_n.border_width_left, sb_h.border_width_left, "%s '%s' normal/hover border width match (no shift)" % [tag, sid])

		tree.root.remove_child(geo)
		geo.free()
		tree.root.remove_child(nav)
		nav.free()

	if loc != null:
		loc.call("set_locale", prev_loc)


func _check_buttons_non_shifting(node: Node, violations: Array[String]) -> void:
	if node is Button and not (node is CheckBox) and not (node is CheckButton):
		var btn: Button = node as Button
		var sb_n: StyleBox = btn.get_theme_stylebox("normal")
		if sb_n is StyleBoxFlat:
			var n_flat: StyleBoxFlat = sb_n as StyleBoxFlat
			var b_label: String = "'%s' (%s)" % [btn.name, btn.text.substr(0, 24)]
			if n_flat.content_margin_left < 4.0 or n_flat.content_margin_right < 4.0:
				violations.append("%s normal unset/tight margin (L=%.1f R=%.1f)" % [b_label, n_flat.content_margin_left, n_flat.content_margin_right])
			for st: String in ["hover", "pressed", "focus"]:
				var sb_x: StyleBox = btn.get_theme_stylebox(st)
				if sb_x is StyleBoxFlat:
					var x_flat: StyleBoxFlat = sb_x as StyleBoxFlat
					if (
						not is_equal_approx(x_flat.content_margin_left, n_flat.content_margin_left)
						or not is_equal_approx(x_flat.content_margin_right, n_flat.content_margin_right)
						or x_flat.border_width_left != n_flat.border_width_left
						or x_flat.border_width_right != n_flat.border_width_right
					):
						violations.append("%s %s mismatch (L=%.1f/%d vs normal L=%.1f/%d)" % [
							b_label, st,
							x_flat.content_margin_left, x_flat.border_width_left,
							n_flat.content_margin_left, n_flat.border_width_left,
						])
			if btn.has_theme_stylebox_override("disabled"):
				var sb_d: StyleBox = btn.get_theme_stylebox("disabled")
				if sb_d is StyleBoxFlat:
					var d_flat: StyleBoxFlat = sb_d as StyleBoxFlat
					if (
						not is_equal_approx(d_flat.content_margin_left, n_flat.content_margin_left)
						or not is_equal_approx(d_flat.content_margin_right, n_flat.content_margin_right)
					):
						violations.append("%s disabled margin mismatch (L=%.1f vs normal L=%.1f)" % [
							b_label, d_flat.content_margin_left, n_flat.content_margin_left,
						])
	for child: Node in node.get_children():
		_check_buttons_non_shifting(child, violations)


func _test_all_screens_buttons_non_shifting(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.credits = 1000
	state.resources["steelite"] = 20
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)
	var sim := GeoscapeSim.new(state, game_data)
	if not state.fighters.is_empty():
		roster.assign_pilot_to_fighter(state, state.fighters[0], "vega")

	# 1. NewRunScreen
	var nr_packed: PackedScene = ResourceLoader.load("res://scenes/ui/new_run_screen.tscn") as PackedScene
	if nr_packed != null:
		var nr: Control = nr_packed.instantiate() as Control
		tree.root.add_child(nr)
		nr.call("setup_screen", {}, {})
		var v: Array[String] = []
		_check_buttons_non_shifting(nr, v)
		t.expect_eq(v.size(), 0, "NewRunScreen buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(nr)
		nr.free()

	# 2. GeoscapeScreen
	var geo_packed: PackedScene = ResourceLoader.load(GEOSCAPE_SCENE_PATH) as PackedScene
	if geo_packed != null:
		var geo: Control = geo_packed.instantiate() as Control
		tree.root.add_child(geo)
		geo.call("setup_geoscape", state, sim)
		var v: Array[String] = []
		_check_buttons_non_shifting(geo, v)
		t.expect_eq(v.size(), 0, "GeoscapeScreen buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(geo)
		geo.free()

	# 3. SoldiersScreen
	var s_packed: PackedScene = ResourceLoader.load("res://scenes/base/soldiers_screen.tscn") as PackedScene
	if s_packed != null:
		var s: Control = s_packed.instantiate() as Control
		tree.root.add_child(s)
		s.call("setup_screen", state, ops, roster, "base_hq")
		var v: Array[String] = []
		_check_buttons_non_shifting(s, v)
		t.expect_eq(v.size(), 0, "SoldiersScreen buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(s)
		s.free()

	# 4. InterceptorsScreen
	var i_packed: PackedScene = ResourceLoader.load("res://scenes/base/interceptors_screen.tscn") as PackedScene
	if i_packed != null:
		var ic: Control = i_packed.instantiate() as Control
		tree.root.add_child(ic)
		ic.call("setup_screen", state, ops, roster, "base_hq")
		var v: Array[String] = []
		_check_buttons_non_shifting(ic, v)
		t.expect_eq(v.size(), 0, "InterceptorsScreen buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(ic)
		ic.free()

	# 5. ManufacturingScreen + NewProductionModal
	var m_packed: PackedScene = ResourceLoader.load(MFG_SCENE_PATH) as PackedScene
	if m_packed != null:
		var m: Control = m_packed.instantiate() as Control
		tree.root.add_child(m)
		m.call("setup_screen", state, ops, roster, "base_hq")
		m.call("open_new_production_modal")
		var v: Array[String] = []
		_check_buttons_non_shifting(m, v)
		t.expect_eq(v.size(), 0, "ManufacturingScreen + NewProductionModal buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(m)
		m.free()

	# 6. ResearchScreen + NewResearchModal
	var r_packed: PackedScene = ResourceLoader.load(RES_SCENE_PATH) as PackedScene
	if r_packed != null:
		var r: Control = r_packed.instantiate() as Control
		tree.root.add_child(r)
		r.call("setup_screen", state, ops, roster, "base_hq")
		r.call("open_new_research_modal")
		var v: Array[String] = []
		_check_buttons_non_shifting(r, v)
		t.expect_eq(v.size(), 0, "ResearchScreen + NewResearchModal buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(r)
		r.free()

	# 7. BaseBuildingScreen
	var b_packed: PackedScene = ResourceLoader.load(BLD_SCENE_PATH) as PackedScene
	if b_packed != null:
		var b: Control = b_packed.instantiate() as Control
		tree.root.add_child(b)
		b.call("setup_screen", state, ops, roster, "base_hq")
		var v: Array[String] = []
		_check_buttons_non_shifting(b, v)
		t.expect_eq(v.size(), 0, "BaseBuildingScreen buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(b)
		b.free()

	# 8. EncyclopediaScreen
	var e_packed: PackedScene = ResourceLoader.load(ENCYC_SCENE_PATH) as PackedScene
	if e_packed != null:
		var e: Control = e_packed.instantiate() as Control
		tree.root.add_child(e)
		e.call("setup_screen", state, ops, roster, "base_hq")
		var v: Array[String] = []
		_check_buttons_non_shifting(e, v)
		t.expect_eq(v.size(), 0, "EncyclopediaScreen buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(e)
		e.free()

	# 9. MissionScreen (with active mission so inline skill buttons render)
	var ms_packed: PackedScene = ResourceLoader.load("res://scenes/mission/mission_screen.tscn") as PackedScene
	if ms_packed != null:
		var ms: Control = ms_packed.instantiate() as Control
		tree.root.add_child(ms)
		var sq: Array[Dictionary] = state.prepare_mission_squad(["rex", "nova", "pip"], game_data)
		ms.call("start_mission", state, {"id": "site_qa", "mission_type": "landed_ufo", "difficulty_tier": "cadet", "max_tier": 2}, sq)
		var v: Array[String] = []
		_check_buttons_non_shifting(ms, v)
		t.expect_eq(v.size(), 0, "MissionScreen buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(ms)
		ms.free()

	# 10. PostMissionScreen
	var pm_packed: PackedScene = ResourceLoader.load("res://scenes/mission/post_mission_screen.tscn") as PackedScene
	if pm_packed != null:
		var pm: Control = pm_packed.instantiate() as Control
		tree.root.add_child(pm)
		var v: Array[String] = []
		_check_buttons_non_shifting(pm, v)
		t.expect_eq(v.size(), 0, "PostMissionScreen buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(pm)
		pm.free()

	# 11. InterceptionModal
	var im_packed: PackedScene = ResourceLoader.load("res://scenes/geoscape/interception_modal.tscn") as PackedScene
	if im_packed != null:
		var im: Control = im_packed.instantiate() as Control
		tree.root.add_child(im)
		var ufo: Dictionary = sim.spawn_ufo("scout", 1, Vector2(0.45, 0.30), Vector2(0.51, 0.27))
		var pilot: Dictionary = state.get_pilot("vega")
		if not state.fighters.is_empty() and not pilot.is_empty() and not ufo.is_empty():
			im.call("open_interception", sim, state.fighters[0], pilot, ufo)
		var v: Array[String] = []
		_check_buttons_non_shifting(im, v)
		t.expect_eq(v.size(), 0, "InterceptionModal buttons non-shifting (violations: %s)" % "; ".join(v))
		tree.root.remove_child(im)
		im.free()
