# res://tests/test_runner.gd
# Zero-dependency Godot 4 headless test runner for Project Star Squad.
# Usage: godot --headless --path . --script res://tests/test_runner.gd
extends SceneTree

const TESTS_DIR: String = "res://tests"
const GAME_DATA_SCRIPT_PATH: String = "res://scripts/autoload/game_data.gd"
const LOC_SCRIPT_PATH: String = "res://scripts/autoload/loc.gd"
const EXCLUDED_FILES: Array[String] = [
	"test_runner.gd",
	"test_context.gd",
]


var _owned_game_data: bool = false
var _owned_loc: bool = false


func _initialize() -> void:
	# Defer execution to Frame 1 so root and project Autoloads (GameData, Loc)
	# have entered the tree and executed _ready() identically to launching main.tscn.
	process_frame.connect(_execute_all_suites, CONNECT_ONE_SHOT)


func _execute_all_suites() -> void:
	var ctx := TestContext.new()
	var suite_files: Array[String] = _discover_test_suites()
	var suites_executed: int = 0

	print("=== Project Star Squad Headless GDScript QA Runner ===")
	print("Discovered %d test suite(s) in %s" % [suite_files.size(), TESTS_DIR])

	var game_data: Node = _ensure_game_data_node(ctx)
	var loc_node: Node = _ensure_loc_node(ctx)
	if game_data == null:
		if _owned_loc:
			_free_if_node(loc_node)
		print("QA_SUMMARY: passed=%d failed=%d suites=%d" % [ctx.passed, ctx.failed, suites_executed])
		quit(1)
		return

	for file_name: String in suite_files:
		var suite_path: String = TESTS_DIR.path_join(file_name)
		var suite_name: String = file_name.get_basename()
		ctx.set_suite(suite_name)
		suites_executed += 1
		print("\n--- Running %s ---" % file_name)

		var loaded_res: Resource = ResourceLoader.load(suite_path)
		if loaded_res == null or not (loaded_res is Script):
			ctx.record_failure("load suite script", "failed to load Script at '%s'" % suite_path)
			continue

		var script_res: Script = loaded_res as Script
		var suite_instance: Variant = script_res.new()
		if suite_instance == null:
			ctx.record_failure("instantiate suite", "Script.new() returned null for '%s'" % suite_path)
			continue

		if not suite_instance.has_method("run"):
			ctx.record_failure("suite entrypoint", "missing run(t: TestContext, game_data: Node) -> bool")
			_free_if_node(suite_instance)
			continue

		var finished: Variant = suite_instance.call("run", ctx, game_data)
		if typeof(finished) != TYPE_BOOL or not bool(finished):
			ctx.record_failure("suite did not finish", "run() did not return true (got %s)" % str(finished))

		_free_if_node(suite_instance)

	# Cleanly detach and free only runner-created autoload instances to prevent orphan-node leaks
	if _owned_loc:
		_free_if_node(loc_node)
	if _owned_game_data:
		_free_if_node(game_data)

	# Allow one process_frame tick to flush SceneTree::delete_queue (queue_free'd UI nodes) before quitting.
	process_frame.connect(_finalize_and_quit.bind(ctx, suites_executed), CONNECT_ONE_SHOT)


func _finalize_and_quit(ctx: TestContext, suites_executed: int) -> void:
	print("\nQA_SUMMARY: passed=%d failed=%d suites=%d" % [ctx.passed, ctx.failed, suites_executed])
	if ctx.failed == 0 and ctx.passed > 0:
		quit(0)
	else:
		quit(1)


func _ensure_game_data_node(ctx: TestContext) -> Node:
	ctx.set_suite("test_runner")
	var existing: Node = root.get_node_or_null("GameData")
	if existing != null:
		_owned_game_data = false
		if not bool(existing.get("is_loaded")):
			existing.call("load_all_data")
		return existing

	var script_res: Resource = ResourceLoader.load(GAME_DATA_SCRIPT_PATH)
	if script_res == null or not (script_res is Script):
		ctx.record_failure("load GameData script", "could not load '%s'" % GAME_DATA_SCRIPT_PATH)
		return null

	var node_variant: Variant = (script_res as Script).new()
	if not (node_variant is Node):
		ctx.record_failure("instantiate GameData", "GameData is not a Node")
		return null

	var game_data: Node = node_variant as Node
	game_data.name = "GameData"
	root.add_child(game_data)
	_owned_game_data = true
	if not bool(game_data.get("is_loaded")):
		game_data.call("load_all_data")
	return game_data


func _ensure_loc_node(_ctx: TestContext) -> Node:
	var existing: Node = root.get_node_or_null("Loc")
	if existing != null:
		_owned_loc = false
		if not bool(existing.get("is_loaded")):
			existing.call("load_all_catalogs")
		return existing

	if not ResourceLoader.exists(LOC_SCRIPT_PATH):
		return null
	var script_res: Resource = ResourceLoader.load(LOC_SCRIPT_PATH)
	if script_res == null or not (script_res is Script):
		return null
	var node_variant: Variant = (script_res as Script).new()
	if not (node_variant is Node):
		return null
	var loc_node: Node = node_variant as Node
	loc_node.name = "Loc"
	root.add_child(loc_node)
	_owned_loc = true
	if not bool(loc_node.get("is_loaded")):
		loc_node.call("load_all_catalogs")
	return loc_node


func _discover_test_suites() -> Array[String]:
	var found: Array[String] = []
	var dir: DirAccess = DirAccess.open(TESTS_DIR)
	if dir == null:
		return found

	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if not dir.current_is_dir():
			if entry.begins_with("test_") and entry.ends_with(".gd") and not EXCLUDED_FILES.has(entry):
				found.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	found.sort()
	return found


func _free_if_node(obj: Variant) -> void:
	if obj is Node:
		var node: Node = obj as Node
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.free()
