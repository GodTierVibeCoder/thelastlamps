class_name LdtkMap
extends RefCounted
## Pure headless LDtk 1.5.x JSON parser for 16x16 top-down dungeon floors.
## Extracts IntGrid sensory tile flags (TILE_WALL, TILE_FOG, TILE_WATER, TILE_TUBE_LINK,
## TILE_DAMP_WALL, TILE_BEAM_SWEEP, TILE_MIRROR, TILE_DOOR), entity instances,
## deterministic grid line-of-sight / 90-degree mirror bounce checks, and merged wall rects
## for LightOccluder2D generation. Zero Node or UI scene imports.

const FLAG_EMPTY := "EMPTY"
const FLAG_WALL := "TILE_WALL"
const FLAG_FLOOR := "TILE_FLOOR"
const FLAG_FOG := "TILE_FOG"
const FLAG_WATER := "TILE_WATER"
const FLAG_TUBE_LINK := "TILE_TUBE_LINK"
const FLAG_DAMP_WALL := "TILE_DAMP_WALL"
const FLAG_BEAM_SWEEP := "TILE_BEAM_SWEEP"
const FLAG_MIRROR := "TILE_MIRROR"
const FLAG_DOOR := "TILE_DOOR"

const DEFAULT_INTGRID_MAP := {
	1: FLAG_WALL,
	2: FLAG_FLOOR,
	3: FLAG_FOG,
	4: FLAG_WATER,
	5: FLAG_TUBE_LINK,
	6: FLAG_DAMP_WALL,
	7: FLAG_BEAM_SWEEP,
	8: FLAG_MIRROR,
	9: FLAG_DOOR,
}

var source_path: String = ""
var json_version: String = ""
var default_grid_size: int = 16
var is_loaded: bool = false
var load_errors: Array[String] = []

var intgrid_defs: Dictionary = {} # layer_identifier -> {int_val -> flag_identifier}
var rooms: Dictionary = {}        # room_id -> parsed room dict
var room_order: Array[String] = []


func load_from_file(ldtk_path: String) -> bool:
	_reset()
	source_path = ldtk_path

	if not FileAccess.file_exists(ldtk_path):
		load_errors.append("Missing LDtk file: %s" % ldtk_path)
		return false

	var file := FileAccess.open(ldtk_path, FileAccess.READ)
	if file == null:
		load_errors.append("Failed to open LDtk file: %s" % ldtk_path)
		return false
	var raw_text := file.get_as_text()
	file.close()

	var json := JSON.new()
	if json.parse(raw_text) != OK:
		load_errors.append("Invalid LDtk JSON in %s line %d: %s" % [ldtk_path, json.get_error_line(), json.get_error_message()])
		return false

	if typeof(json.data) != TYPE_DICTIONARY:
		load_errors.append("LDtk root must be a Dictionary: %s" % ldtk_path)
		return false

	return load_from_dict(json.data, ldtk_path)


func load_from_dict(data: Dictionary, ldtk_path: String = "") -> bool:
	_reset()
	source_path = ldtk_path

	if not data.has("levels") or typeof(data["levels"]) != TYPE_ARRAY:
		load_errors.append("LDtk JSON missing 'levels' array")
		return false

	json_version = String(data.get("jsonVersion", ""))
	default_grid_size = int(data.get("defaultGridSize", 16))

	var defs: Dictionary = data.get("defs", {})
	for layer_def in defs.get("layers", []):
		if typeof(layer_def) != TYPE_DICTIONARY:
			continue
		if String(layer_def.get("type", "")) == "IntGrid":
			var lid := String(layer_def.get("identifier", "IntGrid"))
			var val_map: Dictionary = {}
			for igv in layer_def.get("intGridValues", []):
				if typeof(igv) == TYPE_DICTIONARY:
					val_map[int(igv.get("value", 0))] = String(igv.get("identifier", FLAG_EMPTY))
			intgrid_defs[lid] = val_map

	for raw_level in data["levels"]:
		if typeof(raw_level) != TYPE_DICTIONARY:
			continue
		var parsed := _parse_level(raw_level)
		var rid := String(parsed["room_id"])
		rooms[rid] = parsed
		room_order.append(rid)

	if rooms.is_empty():
		load_errors.append("LDtk file contains 0 levels")
		return false

	is_loaded = load_errors.is_empty()
	return is_loaded


func get_room_ids() -> Array[String]:
	return room_order.duplicate()


func has_room(room_id: String) -> bool:
	return rooms.has(room_id)


func get_room(room_id: String) -> Dictionary:
	if rooms.has(room_id):
		return rooms[room_id].duplicate(true)
	return {}


func get_cell_flag(room_id: String, cell: Vector2i) -> String:
	if not rooms.has(room_id):
		return FLAG_WALL
	var room: Dictionary = rooms[room_id]
	var w := int(room["grid_width"])
	var h := int(room["grid_height"])
	if cell.x < 0 or cell.y < 0 or cell.x >= w or cell.y >= h:
		return FLAG_WALL
	var grid: Array = room["intgrid"]
	var idx := cell.y * w + cell.x
	if idx < 0 or idx >= grid.size():
		return FLAG_EMPTY
	var raw_val := int(grid[idx])
	var val_map: Dictionary = room["intgrid_value_map"]
	if val_map.has(raw_val):
		return String(val_map[raw_val])
	if DEFAULT_INTGRID_MAP.has(raw_val):
		return String(DEFAULT_INTGRID_MAP[raw_val])
	return FLAG_EMPTY


func is_wall(room_id: String, cell: Vector2i) -> bool:
	var flag := get_cell_flag(room_id, cell)
	return flag == FLAG_WALL or flag == FLAG_DAMP_WALL


func is_walkable(room_id: String, cell: Vector2i) -> bool:
	if not rooms.has(room_id):
		return false
	var flag := get_cell_flag(room_id, cell)
	return flag != FLAG_WALL and flag != FLAG_DAMP_WALL and flag != FLAG_EMPTY


func has_tile_flag(room_id: String, cell: Vector2i, flag_name: String) -> bool:
	return get_cell_flag(room_id, cell) == flag_name


func find_cells_with_flag(room_id: String, flag_name: String) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not rooms.has(room_id):
		return result
	var room: Dictionary = rooms[room_id]
	var w := int(room["grid_width"])
	var h := int(room["grid_height"])
	for y in range(h):
		for x in range(w):
			var c := Vector2i(x, y)
			if get_cell_flag(room_id, c) == flag_name:
				result.append(c)
	return result


func has_line_of_sight(
	room_id: String,
	from_cell: Vector2i,
	to_cell: Vector2i,
	max_range: int = 12,
	fog_range_cap: int = 3
) -> Dictionary:
	var dist := absi(to_cell.x - from_cell.x) + absi(to_cell.y - from_cell.y)
	var line := _bresenham_cells(from_cell, to_cell)
	var passed_fog := false

	for i in range(1, line.size()):
		var c := line[i]
		var flag := get_cell_flag(room_id, c)
		if flag == FLAG_FOG:
			passed_fog = true
		var is_endpoint := (i == line.size() - 1)
		if (flag == FLAG_WALL or flag == FLAG_DAMP_WALL) and not is_endpoint:
			return {
				"clear": false,
				"blocked_by": flag,
				"blocked_at": c,
				"passed_fog": passed_fog,
				"distance": dist,
			}

	var effective_range := fog_range_cap if passed_fog else max_range
	if dist > effective_range:
		return {
			"clear": false,
			"blocked_by": FLAG_FOG if passed_fog else "OUT_OF_RANGE",
			"blocked_at": to_cell,
			"passed_fog": passed_fog,
			"distance": dist,
		}

	return {
		"clear": true,
		"blocked_by": "",
		"blocked_at": Vector2i(-1, -1),
		"passed_fog": passed_fog,
		"distance": dist,
	}


func can_bounce_gaze_via_mirror(
	room_id: String,
	from_cell: Vector2i,
	mirror_cell: Vector2i,
	target_cell: Vector2i,
	max_leg_range: int = 10
) -> bool:
	if not has_tile_flag(room_id, mirror_cell, FLAG_MIRROR):
		return false
	var v1 := mirror_cell - from_cell
	var v2 := target_cell - mirror_cell
	if v1 == Vector2i.ZERO or v2 == Vector2i.ZERO:
		return false
	# 90-degree corner bounce requires orthogonal ray segments.
	if v1.x * v2.x + v1.y * v2.y != 0:
		return false
	var leg1 := has_line_of_sight(room_id, from_cell, mirror_cell, max_leg_range)
	if not bool(leg1["clear"]):
		return false
	var leg2 := has_line_of_sight(room_id, mirror_cell, target_cell, max_leg_range)
	return bool(leg2["clear"])


func get_entities(room_id: String, entity_type: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not rooms.has(room_id):
		return result
	for ent in rooms[room_id]["entities"]:
		if entity_type.is_empty() or String(ent["identifier"]) == entity_type:
			result.append(ent.duplicate(true))
	return result


func find_entity_by_field(field_name: String, expected_value: Variant) -> Dictionary:
	for rid in room_order:
		for ent in rooms[rid]["entities"]:
			var fields: Dictionary = ent.get("fields", {})
			if fields.has(field_name) and fields[field_name] == expected_value:
				return {
					"room_id": rid,
					"entity": ent.duplicate(true),
				}
	return {}


func extract_wall_rects(room_id: String) -> Array[Rect2i]:
	var rects: Array[Rect2i] = []
	if not rooms.has(room_id):
		return rects
	var room: Dictionary = rooms[room_id]
	var w := int(room["grid_width"])
	var h := int(room["grid_height"])
	var gs := int(room["grid_size"])

	for y in range(h):
		var run_start := -1
		for x in range(w + 1):
			var solid := (x < w) and is_wall(room_id, Vector2i(x, y))
			if solid and run_start == -1:
				run_start = x
			elif not solid and run_start != -1:
				var run_len := x - run_start
				rects.append(Rect2i(run_start * gs, y * gs, run_len * gs, gs))
				run_start = -1
	return rects


func _parse_level(raw_level: Dictionary) -> Dictionary:
	var identifier := String(raw_level.get("identifier", "ROOM_UNKNOWN"))
	var fields := _parse_field_instances(raw_level.get("fieldInstances", []))
	var room_id := String(fields.get("room_id", identifier))
	var district_id := String(fields.get("district_id", "ZONE_0_DRY_SLUICES"))
	var px_wid := int(raw_level.get("pxWid", 0))
	var px_hei := int(raw_level.get("pxHei", 0))

	var grid_size := default_grid_size
	var grid_width := px_wid / maxi(1, grid_size)
	var grid_height := px_hei / maxi(1, grid_size)
	var intgrid: Array[int] = []
	var intgrid_value_map: Dictionary = DEFAULT_INTGRID_MAP.duplicate()
	var entities: Array[Dictionary] = []

	for layer in raw_level.get("layerInstances", []):
		if typeof(layer) != TYPE_DICTIONARY:
			continue
		var ltype := String(layer.get("__type", ""))
		var lid := String(layer.get("__identifier", ""))
		if ltype == "IntGrid":
			grid_size = int(layer.get("__gridSize", default_grid_size))
			grid_width = int(layer.get("__cWid", grid_width))
			grid_height = int(layer.get("__cHei", grid_height))
			if intgrid_defs.has(lid):
				intgrid_value_map = intgrid_defs[lid].duplicate()
			intgrid.clear()
			for v in layer.get("intGridCsv", []):
				intgrid.append(int(v))
		elif ltype == "Entities":
			for raw_ent in layer.get("entityInstances", []):
				if typeof(raw_ent) != TYPE_DICTIONARY:
					continue
				var grid_arr: Array = raw_ent.get("__grid", [0, 0])
				var px_arr: Array = raw_ent.get("px", [0, 0])
				entities.append({
					"identifier": String(raw_ent.get("__identifier", "")),
					"iid": String(raw_ent.get("iid", "")),
					"grid": Vector2i(int(grid_arr[0]), int(grid_arr[1])),
					"px": Vector2i(int(px_arr[0]), int(px_arr[1])),
					"size": Vector2i(int(raw_ent.get("width", grid_size)), int(raw_ent.get("height", grid_size))),
					"fields": _parse_field_instances(raw_ent.get("fieldInstances", [])),
				})

	var neighbours: Array[Dictionary] = []
	for nb in raw_level.get("__neighbours", []):
		if typeof(nb) == TYPE_DICTIONARY:
			neighbours.append({
				"level_iid": String(nb.get("levelIid", "")),
				"dir": String(nb.get("dir", "")),
			})

	return {
		"identifier": identifier,
		"iid": String(raw_level.get("iid", "")),
		"uid": int(raw_level.get("uid", 0)),
		"room_id": room_id,
		"district_id": district_id,
		"world_pos": Vector2i(int(raw_level.get("worldX", 0)), int(raw_level.get("worldY", 0))),
		"px_size": Vector2i(px_wid, px_hei),
		"grid_size": grid_size,
		"grid_width": grid_width,
		"grid_height": grid_height,
		"intgrid": intgrid,
		"intgrid_value_map": intgrid_value_map,
		"entities": entities,
		"neighbours": neighbours,
		"fields": fields,
	}


func _parse_field_instances(raw_fields: Array) -> Dictionary:
	var out: Dictionary = {}
	for f in raw_fields:
		if typeof(f) != TYPE_DICTIONARY:
			continue
		var key := String(f.get("__identifier", ""))
		if not key.is_empty():
			out[key] = f.get("__value", null)
	return out


static func _bresenham_cells(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var x0 := from_cell.x
	var y0 := from_cell.y
	var x1 := to_cell.x
	var y1 := to_cell.y

	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy

	while true:
		cells.append(Vector2i(x0, y0))
		if x0 == x1 and y0 == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return cells


func _reset() -> void:
	source_path = ""
	json_version = ""
	default_grid_size = 16
	is_loaded = false
	load_errors.clear()
	intgrid_defs.clear()
	rooms.clear()
	room_order.clear()
