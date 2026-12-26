# res://tests/test_ux_phase2_roster_screens.gd
# Test-first QA suite for UX Overhaul Phase 2:
#   A. Shared ManagementNavBar
#   B. Tactile Drag-and-Drop (InventoryItemTile, EquipmentDropSlot, InventoryDropTray)
#   C. Dedicated SoldiersScreen (equip/swap/tray-unequip, XP upgrade, quick-equip, locales)
#   D. Dedicated InterceptorsScreen (pod drop, pilot assign/swap, KO/in-flight guards, locales)
extends RefCounted

const NAV_BAR_SCENE_PATH: String = "res://scenes/ui/management_nav_bar.tscn"
const DROP_SLOT_SCRIPT_PATH: String = "res://scripts/ui/equipment_drag_slot.gd"
const ITEM_TILE_SCRIPT_PATH: String = "res://scripts/ui/inventory_item_tile.gd"
const DROP_TRAY_SCRIPT_PATH: String = "res://scripts/ui/inventory_drop_tray.gd"
const SOLDIERS_SCENE_PATH: String = "res://scenes/base/soldiers_screen.tscn"
const INTERCEPTORS_SCENE_PATH: String = "res://scenes/base/interceptors_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	t.expect_true(ResourceLoader.exists(NAV_BAR_SCENE_PATH), "ManagementNavBar scene exists")
	t.expect_true(ResourceLoader.exists(DROP_SLOT_SCRIPT_PATH), "EquipmentDropSlot script exists")
	t.expect_true(ResourceLoader.exists(ITEM_TILE_SCRIPT_PATH), "InventoryItemTile script exists")
	t.expect_true(ResourceLoader.exists(DROP_TRAY_SCRIPT_PATH), "InventoryDropTray script exists")
	t.expect_true(ResourceLoader.exists(SOLDIERS_SCENE_PATH), "SoldiersScreen scene exists")
	t.expect_true(ResourceLoader.exists(INTERCEPTORS_SCENE_PATH), "InterceptorsScreen scene exists")

	if ResourceLoader.exists(DROP_SLOT_SCRIPT_PATH):
		_test_drop_slot_category_validation(t)
	if ResourceLoader.exists(SOLDIERS_SCENE_PATH):
		_test_soldiers_screen(t, game_data)
	if ResourceLoader.exists(INTERCEPTORS_SCENE_PATH):
		_test_interceptors_screen(t, game_data)
	return true


func _test_drop_slot_category_validation(t: TestContext) -> void:
	var slot_script: GDScript = ResourceLoader.load(DROP_SLOT_SCRIPT_PATH) as GDScript
	t.expect_true(slot_script != null, "EquipmentDropSlot script loads")
	if slot_script == null:
		return

	var w_slot: Control = slot_script.new() as Control
	var a_slot: Control = slot_script.new() as Control
	var p_slot: Control = slot_script.new() as Control
	var pilot_slot: Control = slot_script.new() as Control

	w_slot.call("configure_slot", "weapon", ["weapon"], "Weapon")
	a_slot.call("configure_slot", "armor", ["armor"], "Armor")
	p_slot.call("configure_slot", "pod_0", ["fighter_upgrade"], "Pod")
	pilot_slot.call("configure_slot", "pilot", ["pilot"], "Pilot")

	var weapon_payload: Dictionary = {"kind": "weapon", "item_id": "volt_carbine", "source": "inventory"}
	var armor_payload: Dictionary = {"kind": "armor", "item_id": "xeno_vest", "source": "inventory"}
	var pod_payload: Dictionary = {"kind": "fighter_upgrade", "item_id": "fighter_laser_pod", "source": "inventory"}
	var pilot_payload: Dictionary = {"kind": "pilot", "item_id": "vega", "source": "inventory"}

	t.expect_true(bool(w_slot.call("_can_drop_data", Vector2.ZERO, weapon_payload)), "Weapon slot accepts weapon")
	t.expect_false(bool(a_slot.call("_can_drop_data", Vector2.ZERO, weapon_payload)), "Armor slot rejects weapon")
	t.expect_false(bool(p_slot.call("_can_drop_data", Vector2.ZERO, weapon_payload)), "Pod slot rejects weapon")
	t.expect_false(bool(pilot_slot.call("_can_drop_data", Vector2.ZERO, weapon_payload)), "Pilot slot rejects weapon")

	t.expect_true(bool(a_slot.call("_can_drop_data", Vector2.ZERO, armor_payload)), "Armor slot accepts armor")
	t.expect_false(bool(w_slot.call("_can_drop_data", Vector2.ZERO, armor_payload)), "Weapon slot rejects armor")
	t.expect_true(bool(p_slot.call("_can_drop_data", Vector2.ZERO, pod_payload)), "Pod slot accepts fighter_upgrade")
	t.expect_false(bool(pilot_slot.call("_can_drop_data", Vector2.ZERO, pod_payload)), "Pilot slot rejects fighter_upgrade")
	t.expect_true(bool(pilot_slot.call("_can_drop_data", Vector2.ZERO, pilot_payload)), "Pilot slot accepts pilot")
	t.expect_false(bool(p_slot.call("_can_drop_data", Vector2.ZERO, pilot_payload)), "Pod slot rejects pilot")

	w_slot.free()
	a_slot.free()
	p_slot.free()
	pilot_slot.free()


func _test_soldiers_screen(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.storage["volt_carbine"] = 1
	state.storage["breacher_scattergun"] = 1
	state.storage["xeno_vest"] = 1
	var rex: Dictionary = state.get_soldier("rex")
	rex["weapon_id"] = ""
	rex["armor_id"] = ""
	rex["xp"] = 2000
	var brawn_before: int = int((rex.get("attributes", {}) as Dictionary).get("brawn", 10))
	var xp_before: int = int(rex["xp"])

	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	var packed: PackedScene = ResourceLoader.load(SOLDIERS_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "soldiers_screen.tscn loads")
	if packed == null:
		return

	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	t.expect_eq(str(screen.call("get_selected_soldier_id")), "rex", "SoldiersScreen selects Rex by default")

	# 1. Drop volt_carbine onto weapon slot
	var w_slot: Control = screen.call("get_weapon_slot") as Control
	w_slot.call("_drop_data", Vector2.ZERO, {"kind": "weapon", "item_id": "volt_carbine", "source": "inventory"})
	t.expect_eq(str(state.get_soldier("rex").get("weapon_id", "")), "volt_carbine", "Dropping volt_carbine equips it on Rex")
	t.expect_eq(int(state.storage.get("volt_carbine", -1)), 0, "volt_carbine decremented in storage")

	# 2. Swap to breacher_scattergun -> volt_carbine returns to storage
	w_slot.call("_drop_data", Vector2.ZERO, {"kind": "weapon", "item_id": "breacher_scattergun", "source": "inventory"})
	t.expect_eq(str(state.get_soldier("rex").get("weapon_id", "")), "breacher_scattergun", "Dropping breacher_scattergun swaps weapon")
	t.expect_eq(int(state.storage.get("breacher_scattergun", -1)), 0, "breacher_scattergun decremented in storage")
	t.expect_eq(int(state.storage.get("volt_carbine", -1)), 1, "Previous volt_carbine returned to storage")

	# 3. Drop equipped weapon back onto inventory tray -> unequips
	var tray: Control = screen.call("get_inventory_drop_tray") as Control
	tray.call("_drop_data", Vector2.ZERO, {"kind": "weapon", "item_id": "breacher_scattergun", "source": "slot", "slot_id": "weapon"})
	t.expect_eq(str(state.get_soldier("rex").get("weapon_id", "bad")), "", "Dropping weapon onto tray unequips it")
	t.expect_eq(int(state.storage.get("breacher_scattergun", -1)), 1, "Unequipped breacher_scattergun returned to storage")

	# 4. Upgrade Brawn via XP button
	var upg_btn: Button = screen.call("get_attribute_upgrade_button", "brawn") as Button
	t.expect_true(upg_btn != null and not upg_btn.disabled, "Brawn +1 upgrade button enabled with 2000 XP")
	if upg_btn != null:
		upg_btn.pressed.emit()
		var rex_after: Dictionary = state.get_soldier("rex")
		t.expect_eq(int((rex_after.get("attributes", {}) as Dictionary).get("brawn", 0)), brawn_before + 1, "Brawn increased by 1")
		t.expect_true(int(rex_after.get("xp", 9999)) < xp_before, "XP deducted on attribute upgrade")

	# 5. Select second soldier & quick-equip fallback
	var roster_btns: Array = screen.call("get_roster_buttons") as Array
	t.expect_true(roster_btns.size() >= 2, "Roster lists >= 2 soldiers")
	if roster_btns.size() >= 2:
		(roster_btns[1] as Button).pressed.emit()
		var sel_id: String = str(screen.call("get_selected_soldier_id"))
		t.expect_ne(sel_id, "rex", "Selecting second soldier updates dossier")
		var tiles: Array = screen.call("get_inventory_tiles") as Array
		var equipped_quick: bool = false
		for raw_tile: Variant in tiles:
			var tile: Control = raw_tile as Control
			var p: Dictionary = tile.call("get_payload") as Dictionary
			if str(p.get("kind", "")) == "weapon":
				tile.call("trigger_quick_equip")
				equipped_quick = true
				break
		t.expect_true(equipped_quick, "Found weapon InventoryItemTile for quick-equip")
		t.expect_false(str(state.get_soldier(sel_id).get("weapon_id", "")).is_empty(), "Quick-equip equips weapon on selected soldier")

	# 6. Locale switching smoke check
	for loc_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", loc_code)
		t.expect_false(str(screen.call("get_selected_soldier_id")).is_empty(), "SoldiersScreen intact in locale " + loc_code)

	if loc != null:
		loc.call("set_locale", prev_loc)
	tree.root.remove_child(screen)
	screen.free()


func _test_interceptors_screen(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.storage["fighter_laser_pod"] = 1
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	t.expect_true(roster.has_method("assign_pilot_to_fighter"), "RosterManager exposes assign_pilot_to_fighter()")
	if not roster.has_method("assign_pilot_to_fighter"):
		return

	var ir := InterceptionResolver.new(game_data)
	var f1: Dictionary = state.get_fighter("fighter_1")
	var vega: Dictionary = state.get_pilot("vega")
	var ufo: Dictionary = {"id": "ufo_test", "ufo_type": "scout_saucer", "tier": 2}
	var before_previews: Array[Dictionary] = ir.evaluate_pilot_skills(vega, f1, ufo, "cadet")
	var gunnery_before: int = int(before_previews[0].get("success_chance", 0))

	var packed: PackedScene = ResourceLoader.load(INTERCEPTORS_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "interceptors_screen.tscn loads")
	if packed == null:
		return

	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	# 1. Drop fighter_laser_pod onto pod slot 0
	var pod_slots: Array = screen.call("get_pod_slots") as Array
	t.expect_true(pod_slots.size() >= 1, "InterceptorsScreen renders pod drop slots")
	if not pod_slots.is_empty():
		(pod_slots[0] as Control).call("_drop_data", Vector2.ZERO, {
			"kind": "fighter_upgrade",
			"item_id": "fighter_laser_pod",
			"source": "inventory",
		})
	t.expect_true((state.get_fighter("fighter_1").get("upgrades", []) as Array).has("fighter_laser_pod"), "Pod drop installs fighter_laser_pod")
	t.expect_eq(int(state.storage.get("fighter_laser_pod", -1)), 0, "fighter_laser_pod decremented in storage")

	var after_previews: Array[Dictionary] = ir.evaluate_pilot_skills(vega, state.get_fighter("fighter_1"), ufo, "cadet")
	var gunnery_after: int = int(after_previews[0].get("success_chance", 0))
	t.expect_true(gunnery_after > gunnery_before, "Installed laser pod boosts InterceptionResolver gunnery chance (%d -> %d)" % [gunnery_before, gunnery_after])

	# 2. Drop Vega onto pilot slot, then swap to Buzz
	var pilot_slot: Control = screen.call("get_pilot_slot") as Control
	pilot_slot.call("_drop_data", Vector2.ZERO, {"kind": "pilot", "item_id": "vega", "source": "inventory"})
	t.expect_eq(str(state.get_fighter("fighter_1").get("pilot_id", "")), "vega", "Pilot drop assigns Vega to fighter_1")
	t.expect_eq(str(state.get_pilot("vega").get("assigned_fighter_id", "")), "fighter_1", "Vega tracks assigned_fighter_id == fighter_1")

	pilot_slot.call("_drop_data", Vector2.ZERO, {"kind": "pilot", "item_id": "buzz", "source": "inventory"})
	t.expect_eq(str(state.get_fighter("fighter_1").get("pilot_id", "")), "buzz", "Pilot drop swaps Buzz onto fighter_1")
	t.expect_eq(str(state.get_pilot("buzz").get("assigned_fighter_id", "")), "fighter_1", "Buzz tracks assigned_fighter_id == fighter_1")
	t.expect_eq(str(state.get_pilot("vega").get("assigned_fighter_id", "bad")), "", "Previous pilot Vega detached cleanly")

	# 3. Guard checks: KO pilot rejected, in-flight fighter rejected
	state.get_pilot("vega")["knocked_out_for_run"] = true
	var ko_res: Dictionary = roster.call("assign_pilot_to_fighter", state, state.get_fighter("fighter_1"), "vega") as Dictionary
	t.expect_false(bool(ko_res.get("ok", true)), "KO'd pilot cannot be assigned to a fighter")

	state.get_fighter("fighter_1")["status"] = "intercepting"
	var flt_res: Dictionary = roster.call("assign_pilot_to_fighter", state, state.get_fighter("fighter_1"), "") as Dictionary
	t.expect_false(bool(flt_res.get("ok", true)), "Pilot cannot be unassigned while fighter is in flight")
	state.get_fighter("fighter_1")["status"] = "ready"

	# 4. Tray tab switch, fighter selection & locale switching
	screen.call("set_tray_tab", "pilots")
	screen.call("set_tray_tab", "upgrades")
	var f_btns: Array = screen.call("get_fighter_buttons") as Array
	t.expect_true(f_btns.size() >= 2, "Interceptors list shows >= 2 fighters")
	if f_btns.size() >= 2:
		(f_btns[1] as Button).pressed.emit()
		t.expect_ne(str(screen.call("get_selected_fighter_id")), "fighter_1", "Selecting second fighter updates view")

	for loc_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", loc_code)
		t.expect_false(str(screen.call("get_selected_fighter_id")).is_empty(), "InterceptorsScreen intact in locale " + loc_code)

	if loc != null:
		loc.call("set_locale", prev_loc)
	tree.root.remove_child(screen)
	screen.free()
