class_name AsepriteSheet
extends RefCounted
## Pure headless parser for Aseprite CLI-exported JSON spritesheet metadata.
## Supports both --format json-array and --format json-hash exports.
## Zero Node or UI scene imports so animations, frame rects, tags, and gaze/anchor slices
## can be validated headlessly via GUT and consumed cleanly by Phase 2+ scenes.

var source_json_path: String = ""
var image_filename: String = ""
var image_path: String = ""
var sheet_size: Vector2i = Vector2i.ZERO
var is_loaded: bool = false
var load_errors: Array[String] = []

var frames: Array[Dictionary] = [] # [{index, name, rect: Rect2i, duration_ms: int, source_size: Vector2i, trimmed: bool}]
var tags: Dictionary = {}          # tag_name -> {name, from, to, direction}
var layers: Array[Dictionary] = []
var slices: Dictionary = {}        # slice_name -> {name, keys: [{frame, bounds: Rect2i, pivot: Vector2i}]}


func load_from_file(json_path: String) -> bool:
	_reset()
	source_json_path = json_path

	if not FileAccess.file_exists(json_path):
		load_errors.append("Missing Aseprite metadata file: %s" % json_path)
		return false

	var file := FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		load_errors.append("Failed to open Aseprite metadata: %s" % json_path)
		return false
	var raw_text := file.get_as_text()
	file.close()

	var json := JSON.new()
	if json.parse(raw_text) != OK:
		load_errors.append("Invalid JSON in %s line %d: %s" % [json_path, json.get_error_line(), json.get_error_message()])
		return false

	if typeof(json.data) != TYPE_DICTIONARY:
		load_errors.append("Root Aseprite JSON must be a Dictionary: %s" % json_path)
		return false

	return load_from_dict(json.data, json_path)


func load_from_dict(data: Dictionary, json_path: String = "") -> bool:
	_reset()
	source_json_path = json_path

	if not data.has("frames"):
		load_errors.append("Aseprite JSON missing 'frames' field")
		return false

	var meta: Dictionary = data.get("meta", {})
	image_filename = String(meta.get("image", ""))
	if not image_filename.is_empty():
		var base_dir := json_path.get_base_dir()
		image_path = base_dir.path_join(image_filename) if not base_dir.is_empty() else image_filename

	var size_dict: Dictionary = meta.get("size", {})
	sheet_size = Vector2i(int(size_dict.get("w", 0)), int(size_dict.get("h", 0)))

	var raw_frames: Variant = data["frames"]
	if typeof(raw_frames) == TYPE_ARRAY:
		for i in range(raw_frames.size()):
			var entry: Variant = raw_frames[i]
			if typeof(entry) == TYPE_DICTIONARY:
				frames.append(_parse_frame_entry(i, String(entry.get("filename", "frame_%d" % i)), entry))
	elif typeof(raw_frames) == TYPE_DICTIONARY:
		var keys: Array = raw_frames.keys()
		keys.sort()
		for i in range(keys.size()):
			var key := String(keys[i])
			var entry: Variant = raw_frames[keys[i]]
			if typeof(entry) == TYPE_DICTIONARY:
				frames.append(_parse_frame_entry(i, key, entry))
	else:
		load_errors.append("Unsupported Aseprite 'frames' format")
		return false

	if frames.is_empty():
		load_errors.append("Aseprite metadata contains 0 frames")
		return false

	for raw_tag in meta.get("frameTags", []):
		if typeof(raw_tag) != TYPE_DICTIONARY:
			continue
		var tname := String(raw_tag.get("name", ""))
		if tname.is_empty():
			continue
		tags[tname] = {
			"name": tname,
			"from": int(raw_tag.get("from", 0)),
			"to": int(raw_tag.get("to", 0)),
			"direction": String(raw_tag.get("direction", "forward")),
		}

	for raw_layer in meta.get("layers", []):
		if typeof(raw_layer) == TYPE_DICTIONARY:
			layers.append(raw_layer.duplicate(true))

	for raw_slice in meta.get("slices", []):
		if typeof(raw_slice) != TYPE_DICTIONARY:
			continue
		var sname := String(raw_slice.get("name", ""))
		if sname.is_empty():
			continue
		var parsed_keys: Array[Dictionary] = []
		for raw_k in raw_slice.get("keys", []):
			if typeof(raw_k) != TYPE_DICTIONARY:
				continue
			var b: Dictionary = raw_k.get("bounds", {})
			var p: Dictionary = raw_k.get("pivot", {})
			parsed_keys.append({
				"frame": int(raw_k.get("frame", 0)),
				"bounds": Rect2i(int(b.get("x", 0)), int(b.get("y", 0)), int(b.get("w", 0)), int(b.get("h", 0))),
				"pivot": Vector2i(int(p.get("x", 0)), int(p.get("y", 0))),
			})
		slices[sname] = {
			"name": sname,
			"keys": parsed_keys,
		}

	is_loaded = load_errors.is_empty()
	return is_loaded


func get_frame_count() -> int:
	return frames.size()


func get_frame(index: int) -> Dictionary:
	if index >= 0 and index < frames.size():
		return frames[index].duplicate(true)
	return {}


func has_tag(tag_name: String) -> bool:
	return tags.has(tag_name)


func get_tag_names() -> Array[String]:
	var names: Array[String] = []
	for k in tags.keys():
		names.append(String(k))
	names.sort()
	return names


func get_tag_frames(tag_name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not tags.has(tag_name):
		return out
	var t: Dictionary = tags[tag_name]
	var from_idx := clampi(int(t["from"]), 0, frames.size() - 1)
	var to_idx := clampi(int(t["to"]), 0, frames.size() - 1)
	var dir := String(t.get("direction", "forward"))

	if dir == "reverse":
		for i in range(to_idx, from_idx - 1, -1):
			out.append(frames[i].duplicate(true))
	elif dir == "pingpong":
		for i in range(from_idx, to_idx + 1):
			out.append(frames[i].duplicate(true))
		for i in range(to_idx - 1, from_idx, -1):
			out.append(frames[i].duplicate(true))
	else:
		for i in range(from_idx, to_idx + 1):
			out.append(frames[i].duplicate(true))
	return out


func get_tag_duration_ms(tag_name: String) -> int:
	var total := 0
	for f in get_tag_frames(tag_name):
		total += int(f.get("duration_ms", 100))
	return total


func get_slice_anchor(slice_name: String, frame_index: int = 0) -> Vector2i:
	if not slices.has(slice_name):
		return Vector2i.ZERO
	var keys: Array = slices[slice_name].get("keys", [])
	var chosen: Dictionary = {}
	for k in keys:
		if int(k["frame"]) <= frame_index:
			chosen = k
	if chosen.is_empty() and not keys.is_empty():
		chosen = keys[0]
	if chosen.is_empty():
		return Vector2i.ZERO
	var bounds: Rect2i = chosen["bounds"]
	var pivot: Vector2i = chosen["pivot"]
	if pivot != Vector2i.ZERO:
		return bounds.position + pivot
	return bounds.position + (bounds.size / 2)


func has_image_file() -> bool:
	return not image_path.is_empty() and FileAccess.file_exists(image_path)


func _parse_frame_entry(index: int, frame_name: String, entry: Dictionary) -> Dictionary:
	var f: Dictionary = entry.get("frame", {})
	var s: Dictionary = entry.get("sourceSize", {"w": f.get("w", 0), "h": f.get("h", 0)})
	return {
		"index": index,
		"name": frame_name,
		"rect": Rect2i(int(f.get("x", 0)), int(f.get("y", 0)), int(f.get("w", 0)), int(f.get("h", 0))),
		"duration_ms": int(entry.get("duration", 100)),
		"source_size": Vector2i(int(s.get("w", 0)), int(s.get("h", 0))),
		"trimmed": bool(entry.get("trimmed", false)),
	}


func _reset() -> void:
	source_json_path = ""
	image_filename = ""
	image_path = ""
	sheet_size = Vector2i.ZERO
	is_loaded = false
	load_errors.clear()
	frames.clear()
	tags.clear()
	layers.clear()
	slices.clear()
