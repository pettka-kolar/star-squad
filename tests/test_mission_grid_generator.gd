# res://tests/test_mission_grid_generator.gd
# Seeded procedural mission hex grid tests verifying GDD v1.2 topology & 6-neighbor visibility invariants.
extends RefCounted

const RUN_COUNT: int = 20


func run(t: TestContext, game_data: Node) -> bool:
	_verify_size(t, game_data, 5, 5, "landed_ufo", 2)
	if ResourceLoader.exists("res://scripts/mission/hex_math.gd"):
		_verify_size(t, game_data, 7, 7, "alien_outpost", 3)
	return true


func _verify_size(t: TestContext, game_data: Node, cols: int, rows: int, mission_type: String, max_tier: int) -> void:
	var all_dims_ok: bool = true
	var all_start_obj_ok: bool = true
	var all_distance_ok: bool = true
	var all_visibility_ok: bool = true
	var all_challenges_ok: bool = true
	var all_loot_ok: bool = true
	var all_no_bottleneck_ok: bool = true

	var distinct_starts: Dictionary = {}
	var distinct_objs: Dictionary = {}

	for i: int in range(RUN_COUNT):
		var rng := RandomNumberGenerator.new()
		rng.seed = 1000 + i + (cols * 100)
		var gen := MissionGridGenerator.new(game_data, rng)
		var grid: Dictionary
		if cols == 5 and rows == 5:
			grid = gen.generate_mission_grid(mission_type, max_tier)
		else:
			grid = gen.call("generate_mission_grid", mission_type, max_tier, cols, rows) as Dictionary

		var width: int = int(grid.get("width", 0))
		var height: int = int(grid.get("height", 0))
		var tiles: Dictionary = grid.get("tiles", {}) as Dictionary
		var start_coords: Vector2i = grid.get("start_coords", Vector2i(-1, -1)) as Vector2i
		var obj_coords: Vector2i = grid.get("objective_coords", Vector2i(-1, -1)) as Vector2i
		var expected_start_neighbors: Array[Vector2i] = _odd_r_neighbors(start_coords, cols, rows)

		distinct_starts[start_coords] = true
		distinct_objs[obj_coords] = true
		if HexMath.hex_distance(start_coords, obj_coords) < 3:
			all_distance_ok = false

		if width != cols or height != rows or tiles.size() != cols * rows:
			all_dims_ok = false

		var start_count: int = 0
		var obj_count: int = 0
		var cleared_count: int = 0
		var revealed_uncleared_count: int = 0
		var loot_count: int = 0

		for raw_coords: Variant in tiles:
			var coords: Vector2i = raw_coords as Vector2i
			var tile: Dictionary = tiles[coords] as Dictionary
			var ttype: String = str(tile.get("tile_type", ""))
			var is_cleared: bool = bool(tile.get("cleared", false))
			var is_revealed: bool = bool(tile.get("revealed", false))

			if ttype == "start":
				start_count += 1
				if not is_cleared:
					all_start_obj_ok = false
			elif ttype == "objective":
				obj_count += 1
			elif ttype == "loot_cache":
				loot_count += 1

			if is_cleared:
				cleared_count += 1
			elif is_revealed:
				revealed_uncleared_count += 1
				if not expected_start_neighbors.has(coords):
					all_visibility_ok = false

			if ttype != "start":
				var ch: Dictionary = tile.get("challenge", {}) as Dictionary
				var approaches: Array = ch.get("approaches", []) as Array
				if ch.is_empty() or str(ch.get("id", "")).is_empty() or approaches.size() < 2 or int(ch.get("tier", 99)) > max_tier:
					all_challenges_ok = false

		if start_count != 1 or obj_count != 1 or cleared_count != 1:
			all_start_obj_ok = false
		if revealed_uncleared_count != expected_start_neighbors.size():
			all_visibility_ok = false
		if loot_count < 1 or loot_count > 3:
			all_loot_ok = false

		# Menger's Theorem check over 6-neighbor hex adjacency
		for raw_block: Variant in tiles:
			var blocked: Vector2i = raw_block as Vector2i
			if blocked == start_coords or blocked == obj_coords:
				continue
			if not _is_hex_reachable_without(tiles, cols, rows, start_coords, obj_coords, blocked):
				all_no_bottleneck_ok = false
				break

	var tag: String = "%dx%d %s" % [cols, rows, mission_type]
	t.expect_true(all_dims_ok, "all 20 seeded %s hex maps have exact dimensions" % tag)
	t.expect_true(all_start_obj_ok, "all 20 %s hex maps have 1 cleared Start and 1 Objective" % tag)
	t.expect_true(all_distance_ok, "all 20 %s hex maps place Start & Objective >= 3 hexes apart" % tag)
	t.expect_true(distinct_starts.size() >= 3, "%s randomizes Start hex across seeds (%d distinct)" % [tag, distinct_starts.size()])
	t.expect_true(distinct_objs.size() >= 3, "%s randomizes Objective hex across seeds (%d distinct)" % [tag, distinct_objs.size()])
	t.expect_true(all_visibility_ok, "all 20 %s hex maps reveal strictly 6-neighbor hexes of Start" % tag)
	t.expect_true(all_challenges_ok, "all 20 %s hex maps assign valid multi-approach challenges" % tag)
	t.expect_true(all_loot_ok, "all 20 %s hex maps include 1-3 optional loot_cache hexes" % tag)
	t.expect_true(all_no_bottleneck_ok, "all 20 %s hex maps guarantee >=2 vertex-disjoint hex paths" % tag)


func _odd_r_neighbors(coords: Vector2i, cols: int, rows: int) -> Array[Vector2i]:
	var dirs: Array[Vector2i]
	if (coords.y & 1) == 0:
		dirs = [
			Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, -1),
			Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
		]
	else:
		dirs = [
			Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
			Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 1),
		]
	var out: Array[Vector2i] = []
	for d: Vector2i in dirs:
		var n: Vector2i = coords + d
		if n.x >= 0 and n.x < cols and n.y >= 0 and n.y < rows:
			out.append(n)
	return out


func _is_hex_reachable_without(
	tiles: Dictionary,
	cols: int,
	rows: int,
	start_coords: Vector2i,
	goal_coords: Vector2i,
	blocked: Vector2i
) -> bool:
	var queue: Array[Vector2i] = [start_coords]
	var visited: Dictionary = {start_coords: true}
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if cur == goal_coords:
			return true
		for nxt: Vector2i in _odd_r_neighbors(cur, cols, rows):
			if nxt == blocked or not tiles.has(nxt) or visited.has(nxt):
				continue
			visited[nxt] = true
			queue.append(nxt)
	return false
