# res://scripts/mission/mission_grid_generator.gd
# Procedural pointy-top hexagonal mission grid generator for Project Star Squad (GDD v1.2).
# Uses HexMath 6-neighbor adjacency, guarantees >= 2 vertex-disjoint branching paths
# from Start to Objective, and places 1-3 optional off-path Loot Cache hexes.
class_name MissionGridGenerator
extends RefCounted

const GRID_WIDTH: int = 5
const GRID_HEIGHT: int = 5

const CORE_TILE_POOL: Array[String] = [
	"open_terrain",
	"alien_guard",
	"alien_tech",
	"contact_zone",
]

const WEIGHTED_CORE_TYPES: Array[String] = [
	"open_terrain",
	"open_terrain",
	"open_terrain",
	"alien_guard",
	"alien_guard",
	"alien_guard",
	"alien_tech",
	"alien_tech",
	"contact_zone",
	"contact_zone",
]

const PEACE_SUMMIT_CORE_TYPES: Array[String] = [
	"contact_zone",
	"contact_zone",
	"contact_zone",
	"contact_zone",
	"alien_tech",
	"alien_tech",
	"alien_tech",
	"open_terrain",
	"open_terrain",
	"alien_guard",
]

const CITY_CRISIS_CORE_TYPES: Array[String] = [
	"alien_guard",
	"alien_guard",
	"alien_guard",
	"alien_guard",
	"contact_zone",
	"contact_zone",
	"contact_zone",
	"open_terrain",
	"open_terrain",
	"alien_tech",
]

const MOTHERSHIP_CORE_TYPES: Array[String] = [
	"alien_guard",
	"alien_guard",
	"alien_guard",
	"alien_tech",
	"alien_tech",
	"alien_tech",
	"open_terrain",
	"open_terrain",
	"contact_zone",
	"contact_zone",
]

var _data: Node
var _rng: RandomNumberGenerator


func _init(game_data: Node = null, rng: RandomNumberGenerator = null) -> void:
	_data = game_data
	if rng != null:
		_rng = rng
	else:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()


## Generates a pointy-top odd-r hexagonal mission grid dictionary (default 5x5; supports 5x5..8x8).
func generate_mission_grid(
	mission_type: String = "landed_ufo",
	max_tier: int = 2,
	cols: int = GRID_WIDTH,
	rows: int = GRID_HEIGHT
) -> Dictionary:
	var w: int = maxi(4, cols)
	var h: int = maxi(4, rows)

	# Randomly pick Start & Objective hexes with HexMath.hex_distance >= 3
	# and guaranteed >= 2 vertex-disjoint 6-neighbor paths (no single-hex chokepoint).
	var pair_result: Dictionary = _pick_random_start_and_objective_with_dual_paths(w, h)
	var start_coords: Vector2i = pair_result["start"] as Vector2i
	var obj_coords: Vector2i = pair_result["objective"] as Vector2i
	var path_a: Array[Vector2i] = pair_result["path_a"] as Array[Vector2i]
	var path_b: Array[Vector2i] = pair_result["path_b"] as Array[Vector2i]

	var tile_types: Dictionary = {}
	tile_types[start_coords] = "start"
	tile_types[obj_coords] = "objective"

	_assign_varied_path_types(tile_types, path_a, mission_type)
	_assign_varied_path_types(tile_types, path_b, mission_type)

	# Multi-objective Mothership finale: place 2 Shield Pylons along the two routes
	var sub_obj_coords: Array[Vector2i] = []
	if mission_type == "mothership_finale":
		var cand_a: Array[Vector2i] = []
		for c: Vector2i in path_a:
			if c != start_coords and c != obj_coords:
				cand_a.append(c)
		var cand_b: Array[Vector2i] = []
		for c: Vector2i in path_b:
			if c != start_coords and c != obj_coords and not cand_a.has(c):
				cand_b.append(c)
		if not cand_a.is_empty():
			var p1: Vector2i = cand_a[cand_a.size() >> 1]
			tile_types[p1] = "alien_tech"
			sub_obj_coords.append(p1)
		if not cand_b.is_empty():
			var p2: Vector2i = cand_b[cand_b.size() >> 1]
			tile_types[p2] = "alien_tech"
			sub_obj_coords.append(p2)
		if sub_obj_coords.size() < 2:
			for y: int in range(h):
				for x: int in range(w):
					if sub_obj_coords.size() >= 2:
						break
					var sc := Vector2i(x, y)
					if sc != start_coords and sc != obj_coords and not sub_obj_coords.has(sc):
						tile_types[sc] = "alien_tech"
						sub_obj_coords.append(sc)

	# Place 1-2 (5x5) or 2-3 (larger) optional off-path Loot Cache hexes
	var loot_slots: Array[Vector2i] = []
	for y: int in range(h):
		for x: int in range(w):
			var slot := Vector2i(x, y)
			if not tile_types.has(slot):
				loot_slots.append(slot)
	_shuffle_vector2i_array(loot_slots)

	var target_loot: int = _rng.randi_range(1, 2) if w <= 5 else _rng.randi_range(2, 3)
	var placed_loot: int = 0
	for slot: Vector2i in loot_slots:
		if placed_loot >= target_loot:
			break
		if not tile_types.has(slot):
			tile_types[slot] = "loot_cache"
			placed_loot += 1

	# Populate all remaining hexes from the 4 core mission tile types
	for y: int in range(h):
		for x: int in range(w):
			var coords := Vector2i(x, y)
			if tile_types.has(coords):
				continue
			tile_types[coords] = _pick_balanced_core_type(tile_types, coords, w, h, mission_type)

	# Bind concrete challenges from GameData and initialize 6-neighbor hex visibility
	var start_neighbors: Array[Vector2i] = HexMath.get_neighbors(start_coords, w, h)
	var tiles: Dictionary = {}
	var last_challenge_id_by_type: Dictionary = {}
	for y: int in range(h):
		for x: int in range(w):
			var coords := Vector2i(x, y)
			var ttype: String = str(tile_types[coords])
			var is_sub_obj: bool = sub_obj_coords.has(coords)
			var challenge: Dictionary = {}
			if is_sub_obj and _data != null and _data.has_method("get_challenge"):
				challenge = _data.call("get_challenge", "overmind_shield_pylon") as Dictionary
				if challenge.is_empty():
					challenge = _pick_challenge(ttype, mission_type, max_tier, last_challenge_id_by_type)
			elif ttype != "start":
				challenge = _pick_challenge(ttype, mission_type, max_tier, last_challenge_id_by_type)

			var is_start: bool = (coords == start_coords)
			var is_revealed: bool = is_start or start_neighbors.has(coords)
			tiles[coords] = {
				"coords": coords,
				"tile_type": ttype,
				"challenge": challenge,
				"cleared": is_start,
				"revealed": is_revealed,
				"failed_attempts": 0,
				"is_sub_objective": is_sub_obj,
			}

	return {
		"width": w,
		"height": h,
		"mission_type": mission_type,
		"max_tier": max_tier,
		"start_coords": start_coords,
		"objective_coords": obj_coords,
		"sub_objective_coords": sub_obj_coords,
		"tiles": tiles,
		"paths": [path_a, path_b],
	}


func _pick_random_start_and_objective_with_dual_paths(w: int, h: int) -> Dictionary:
	var all_cells: Array[Vector2i] = []
	for y: int in range(h):
		for x: int in range(w):
			all_cells.append(Vector2i(x, y))

	for _attempt: int in range(80):
		var s: Vector2i = all_cells[_rng.randi_range(0, all_cells.size() - 1)]
		var candidates: Array[Vector2i] = []
		for c: Vector2i in all_cells:
			if HexMath.hex_distance(s, c) >= 3:
				candidates.append(c)
		if candidates.is_empty():
			continue
		var o: Vector2i = candidates[_rng.randi_range(0, candidates.size() - 1)]
		if not _has_two_vertex_disjoint_paths(w, h, s, o):
			continue
		var p1: Array[Vector2i] = _bfs_hex_path(w, h, s, o, {})
		var blocked_mid: Dictionary = {}
		for node: Vector2i in p1:
			if node != s and node != o:
				blocked_mid[node] = true
		var p2: Array[Vector2i] = _bfs_hex_path(w, h, s, o, blocked_mid)
		if not p1.is_empty():
			return {"start": s, "objective": o, "path_a": p1, "path_b": p2}

	# Deterministic safe fallback (guaranteed 2 disjoint paths)
	var mid_y: int = h >> 1
	var fs := Vector2i(0, mid_y)
	var fo := Vector2i(w - 1, mid_y)
	return {
		"start": fs,
		"objective": fo,
		"path_a": _build_horizontal_hex_route(w, maxi(0, mid_y - 1)),
		"path_b": _build_horizontal_hex_route(w, mini(h - 1, mid_y + 1)),
	}


func _has_two_vertex_disjoint_paths(w: int, h: int, start_c: Vector2i, goal_c: Vector2i) -> bool:
	for y: int in range(h):
		for x: int in range(w):
			var blk := Vector2i(x, y)
			if blk == start_c or blk == goal_c:
				continue
			if _bfs_hex_path(w, h, start_c, goal_c, {blk: true}).is_empty():
				return false
	return true


func _bfs_hex_path(w: int, h: int, start_c: Vector2i, goal_c: Vector2i, blocked: Dictionary) -> Array[Vector2i]:
	var queue: Array[Vector2i] = [start_c]
	var parent: Dictionary = {start_c: start_c}
	var head: int = 0
	var found: bool = false
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if cur == goal_c:
			found = true
			break
		var neighbors: Array[Vector2i] = HexMath.get_neighbors(cur, w, h)
		_shuffle_vector2i_array(neighbors)
		for nxt: Vector2i in neighbors:
			if blocked.has(nxt) or parent.has(nxt):
				continue
			parent[nxt] = cur
			queue.append(nxt)
	if not found:
		return []
	var path: Array[Vector2i] = []
	var node: Vector2i = goal_c
	while node != start_c:
		path.append(node)
		node = parent[node] as Vector2i
	path.append(start_c)
	path.reverse()
	return path


func _build_horizontal_hex_route(cols: int, row: int) -> Array[Vector2i]:
	var route: Array[Vector2i] = []
	for x: int in range(cols):
		route.append(Vector2i(x, row))
	return route


func _get_core_pool_for_mission(mission_type: String) -> Array[String]:
	match mission_type:
		"peace_summit":
			return PEACE_SUMMIT_CORE_TYPES
		"city_crisis":
			return CITY_CRISIS_CORE_TYPES
		"mothership_finale":
			return MOTHERSHIP_CORE_TYPES
		_:
			return WEIGHTED_CORE_TYPES


func _assign_varied_path_types(tile_types: Dictionary, path: Array[Vector2i], mission_type: String = "") -> void:
	var bag: Array[String] = []
	if mission_type == "peace_summit":
		bag.assign(["contact_zone", "alien_tech", "contact_zone", "open_terrain"])
	else:
		bag.assign(CORE_TILE_POOL)
	_shuffle_string_array(bag)
	for i: int in range(path.size()):
		if not tile_types.has(path[i]):
			tile_types[path[i]] = bag[i % bag.size()]


func _pick_balanced_core_type(tile_types: Dictionary, coords: Vector2i, cols: int, rows: int, mission_type: String = "") -> String:
	var pool: Array[String] = _get_core_pool_for_mission(mission_type)
	var neighbor_types: Array[String] = []
	for n: Vector2i in HexMath.get_neighbors(coords, cols, rows):
		if tile_types.has(n):
			neighbor_types.append(str(tile_types[n]))
	for _attempt: int in range(6):
		var candidate: String = pool[_rng.randi_range(0, pool.size() - 1)]
		if not neighbor_types.has(candidate):
			return candidate
	return pool[_rng.randi_range(0, pool.size() - 1)]


func _pick_challenge(
	tile_type: String,
	mission_type: String,
	max_tier: int,
	last_challenge_id_by_type: Dictionary
) -> Dictionary:
	if _data == null or not _data.has_method("get_challenges_for_tile"):
		return {}

	var pool: Array[Dictionary] = _data.get_challenges_for_tile(tile_type, mission_type, max_tier)
	if pool.is_empty():
		pool = _data.get_challenges_for_tile(tile_type, "", max_tier)
	if pool.is_empty():
		pool = _data.get_challenges_for_tile(tile_type)
	if pool.is_empty():
		return {}

	var last_id: String = str(last_challenge_id_by_type.get(tile_type, ""))
	var chosen: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
	if pool.size() > 1 and str(chosen.get("id", "")) == last_id:
		for _retry: int in range(4):
			var alt: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
			if str(alt.get("id", "")) != last_id:
				chosen = alt
				break

	last_challenge_id_by_type[tile_type] = str(chosen.get("id", ""))
	return chosen


func _shuffle_string_array(arr: Array[String]) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: String = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _shuffle_vector2i_array(arr: Array[Vector2i]) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: Vector2i = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
