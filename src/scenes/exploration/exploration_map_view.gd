class_name ExplorationMapView
extends Node2D
## 16x16 top-down LDtk room renderer with real LightOccluder2D wall occluders,
## dynamic lamp glow, directional POINT/REARGUARD Gaze cones, sensory tile markers,
## world-space noise ripple rings, physical breadcrumbs, and entity tokens.

const TILE_SIZE := 16

var ldtk_map: LdtkMap
var state: ExplorationState
var _occluder_room_id: String = ""
var _occluder_root: Node2D
var _pulse_time: float = 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_occluder_root = Node2D.new()
	_occluder_root.name = "WallOccluders"
	add_child(_occluder_root)


func _process(delta: float) -> void:
	_pulse_time += delta
	if visible:
		queue_redraw()


func update_view(map_ref: LdtkMap, state_ref: ExplorationState) -> void:
	ldtk_map = map_ref
	state = state_ref
	if ldtk_map != null and state != null and state.current_room_id != _occluder_room_id:
		_rebuild_light_occluders(state.current_room_id)
	queue_redraw()


func get_occluder_count() -> int:
	return _occluder_root.get_child_count() if _occluder_root != null else 0


func _rebuild_light_occluders(room_id: String) -> void:
	_occluder_room_id = room_id
	if _occluder_root == null:
		return
	for child in _occluder_root.get_children():
		child.queue_free()
	if ldtk_map == null or not ldtk_map.has_room(room_id):
		return

	var rects := ldtk_map.extract_wall_rects(room_id)
	for r in rects:
		var occ := LightOccluder2D.new()
		var poly := OccluderPolygon2D.new()
		poly.polygon = PackedVector2Array([
			Vector2(r.position.x, r.position.y),
			Vector2(r.position.x + r.size.x, r.position.y),
			Vector2(r.position.x + r.size.x, r.position.y + r.size.y),
			Vector2(r.position.x, r.position.y + r.size.y),
		])
		occ.occluder = poly
		_occluder_root.add_child(occ)


func _draw() -> void:
	if ldtk_map == null or state == null or not ldtk_map.has_room(state.current_room_id):
		return

	var rid := state.current_room_id
	var room := ldtk_map.get_room(rid)
	var gw := int(room["grid_width"])
	var gh := int(room["grid_height"])
	var gs := float(TILE_SIZE)

	# 1. Draw 16x16 sensory tiles
	for y in range(gh):
		for x in range(gw):
			var cell := Vector2i(x, y)
			var flag := ldtk_map.get_cell_flag(rid, cell)
			var rect := Rect2(float(x) * gs, float(y) * gs, gs, gs)
			_draw_tile(rect, flag, x, y)

	# 2. Draw dynamic Lantern glow + POINT / REARGUARD Gaze cones
	var party_center := _cell_center(state.party_cell)
	var fwd := Vector2(state.facing.x, state.facing.y).normalized()
	if fwd == Vector2.ZERO:
		fwd = Vector2(1.0, 0.0)
	var perp := Vector2(-fwd.y, fwd.x)

	if state.lantern_lit:
		draw_circle(party_center, 46.0, Color(0.95, 0.78, 0.36, 0.11))
		draw_circle(party_center, 26.0, Color(0.98, 0.84, 0.44, 0.14))

	# POINT Gaze cone (warm brass)
	var point_poly := PackedVector2Array([
		party_center,
		party_center + fwd * 54.0 + perp * 22.0,
		party_center + fwd * 54.0 - perp * 22.0,
	])
	draw_colored_polygon(point_poly, Color(0.96, 0.84, 0.46, 0.16))
	draw_line(party_center, party_center + fwd * 52.0 + perp * 20.0, Color(0.96, 0.84, 0.46, 0.38), 1.0)
	draw_line(party_center, party_center + fwd * 52.0 - perp * 20.0, Color(0.96, 0.84, 0.46, 0.38), 1.0)

	# REARGUARD Gaze cone (cool steel-blue rear watch)
	var rear_poly := PackedVector2Array([
		party_center,
		party_center - fwd * 34.0 + perp * 14.0,
		party_center - fwd * 34.0 - perp * 14.0,
	])
	draw_colored_polygon(rear_poly, Color(0.52, 0.78, 0.94, 0.12))

	# 3. Draw room entities (Doorways, ScavengeNodes, SpeculatorAlcove, CampSpot)
	for ent in ldtk_map.get_entities(rid, "Doorway"):
		var dc := _cell_center(ent["grid"])
		var did := String(ent.get("fields", {}).get("door_id", ""))
		var scouted := state.scouted_doors.has(did)
		draw_rect(Rect2(dc.x - 6.0, dc.y - 6.0, 12.0, 12.0), Color(0.58, 0.38, 0.22, 1.0), true)
		draw_rect(Rect2(dc.x - 6.0, dc.y - 6.0, 12.0, 12.0), Color(0.46, 0.92, 0.56, 1.0) if scouted else Color(0.94, 0.78, 0.42, 1.0), false, 1.0)

	for ent in ldtk_map.get_entities(rid, "ScavengeNode"):
		var nc := _cell_center(ent["grid"])
		var nid := String(ent.get("fields", {}).get("node_id", ""))
		var done := state.scavenged_nodes.has(nid)
		var box_col := Color(0.24, 0.24, 0.26, 0.75) if done else Color(0.76, 0.60, 0.24, 1.0)
		draw_rect(Rect2(nc.x - 5.0, nc.y - 5.0, 10.0, 10.0), box_col, true)
		draw_rect(Rect2(nc.x - 5.0, nc.y - 5.0, 10.0, 10.0), Color(0.96, 0.88, 0.54, 1.0) if not done else Color(0.40, 0.40, 0.42, 1.0), false, 1.0)
		if not done:
			draw_line(Vector2(nc.x - 4.0, nc.y), Vector2(nc.x + 4.0, nc.y), Color(0.24, 0.16, 0.06, 1.0), 1.0)

	for ent in ldtk_map.get_entities(rid, "SpeculatorAlcove"):
		var ac := _cell_center(ent["grid"])
		draw_rect(Rect2(ac.x - 7.0, ac.y - 7.0, 14.0, 14.0), Color(0.32, 0.18, 0.44, 0.95), true)
		draw_rect(Rect2(ac.x - 7.0, ac.y - 7.0, 14.0, 14.0), Color(0.94, 0.78, 0.40, 1.0), false, 1.0)
		draw_circle(ac, 3.0, Color(0.98, 0.84, 0.36, 1.0))

	for ent in ldtk_map.get_entities(rid, "CampSpot"):
		var cc := _cell_center(ent["grid"])
		draw_rect(Rect2(cc.x - 6.0, cc.y - 6.0, 12.0, 12.0), Color(0.18, 0.26, 0.44, 0.95), true)
		draw_rect(Rect2(cc.x - 6.0, cc.y - 6.0, 12.0, 12.0), Color(0.56, 0.76, 0.98, 1.0), false, 1.0)

	# 4. Draw Physical Breadcrumbs in current room
	for crumb in state.breadcrumbs:
		if String(crumb["room_id"]) != rid or bool(crumb["erased"]):
			continue
		var bc := _cell_center(crumb["cell"])
		var dir_v: Vector2i = crumb["direction"]
		var dvec := Vector2(dir_v.x, dir_v.y).normalized()
		if dvec == Vector2.ZERO:
			dvec = Vector2(1.0, 0.0)
		var is_forged := bool(crumb["forged"])
		var col := Color(0.96, 0.44, 0.36, 1.0) if is_forged else Color(0.92, 0.90, 0.78, 1.0)
		if String(crumb["item_id"]) == ExplorationEngine.BREADCRUMB_PINS:
			col = Color(0.68, 0.84, 0.96, 1.0)
			draw_rect(Rect2(bc.x - 2.0, bc.y - 2.0, 4.0, 4.0), col, true)
		else:
			draw_line(bc - dvec * 4.0, bc + dvec * 4.0, col, 1.5)
			var tip := bc + dvec * 4.0
			var side := Vector2(-dvec.y, dvec.x)
			draw_line(tip, tip - dvec * 2.5 + side * 2.0, col, 1.0)
			draw_line(tip, tip - dvec * 2.5 - side * 2.0, col, 1.0)

	# 5. Draw Enemy Patrols in current room
	for p in state.patrols:
		if String(p["room_id"]) != rid:
			continue
		var pc := _cell_center(p["cell"])
		var alerted := bool(p["alerted"])
		var arch := String(p["archetype"])
		var ecol := Color(0.95, 0.28, 0.30, 1.0) if alerted else Color(0.76, 0.34, 0.34, 0.88)
		if arch == CombatUnit.ARCHETYPE_SOUND_SENSITIVE:
			ecol = Color(0.96, 0.68, 0.26, 1.0) if alerted else Color(0.74, 0.56, 0.28, 0.90)
		elif arch == CombatUnit.ARCHETYPE_TRUST_PREDATOR:
			ecol = Color(0.84, 0.46, 0.96, 1.0)
		draw_circle(pc, 5.0, ecol)
		draw_arc(pc, 6.0, 0.0, TAU, 12, Color(0.08, 0.08, 0.10, 1.0), 1.0)
		if alerted:
			draw_arc(pc, 9.0, 0.0, TAU, 16, Color(0.98, 0.32, 0.28, 0.75), 1.0)

	# 6. Draw World-Space Noise Ripples (SPRINT, TILE_WATER, PROBE_AND_TAP)
	for rip in state.noise_ripples:
		if String(rip["room_id"]) != rid:
			continue
		var rc := _cell_center(rip["cell"])
		var rad := float(int(rip["radius"])) * 6.0
		draw_arc(rc, rad, 0.0, TAU, 24, Color(0.98, 0.76, 0.34, 0.58), 1.0)
		draw_arc(rc, rad * 0.55, 0.0, TAU, 18, Color(0.98, 0.84, 0.46, 0.42), 1.0)

	# 7. Draw Party Token
	draw_circle(party_center, 5.5, Color(0.96, 0.90, 0.68, 1.0))
	draw_arc(party_center, 5.5, 0.0, TAU, 14, Color(0.14, 0.12, 0.10, 1.0), 1.0)
	draw_line(party_center, party_center + fwd * 7.0, Color(0.98, 0.82, 0.32, 1.0), 2.0)


func _draw_tile(rect: Rect2, flag: String, x: int, y: int) -> void:
	var checker := ((x + y) % 2) == 0
	match flag:
		LdtkMap.FLAG_WALL:
			draw_rect(rect, Color(0.11, 0.12, 0.15, 1.0), true)
			draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, 3.0), Color(0.20, 0.22, 0.26, 1.0), true)
			draw_rect(rect, Color(0.06, 0.07, 0.09, 1.0), false, 1.0)
		LdtkMap.FLAG_DAMP_WALL:
			draw_rect(rect, Color(0.11, 0.17, 0.16, 1.0), true)
			draw_rect(rect, Color(0.16, 0.28, 0.25, 1.0), false, 1.0)
		LdtkMap.FLAG_WATER:
			draw_rect(rect, Color(0.10, 0.24, 0.34, 1.0), true)
			draw_line(rect.position + Vector2(3.0, 6.0), rect.position + Vector2(12.0, 6.0), Color(0.24, 0.50, 0.66, 0.70), 1.0)
			draw_line(rect.position + Vector2(5.0, 11.0), rect.position + Vector2(13.0, 11.0), Color(0.24, 0.50, 0.66, 0.55), 1.0)
		LdtkMap.FLAG_FOG:
			draw_rect(rect, Color(0.24, 0.27, 0.32, 1.0), true)
			draw_circle(rect.position + Vector2(8.0, 8.0), 5.0, Color(0.56, 0.62, 0.72, 0.35))
		LdtkMap.FLAG_TUBE_LINK:
			draw_rect(rect, Color(0.20, 0.21, 0.24, 1.0), true)
			draw_circle(rect.position + Vector2(8.0, 8.0), 4.0, Color(0.68, 0.50, 0.22, 0.90))
		LdtkMap.FLAG_BEAM_SWEEP:
			draw_rect(rect, Color(0.28, 0.27, 0.16, 1.0), true)
			draw_rect(rect, Color(0.92, 0.82, 0.36, 0.45), false, 1.0)
		LdtkMap.FLAG_MIRROR:
			draw_rect(rect, Color(0.20, 0.22, 0.26, 1.0), true)
			draw_line(rect.position + Vector2(3.0, 13.0), rect.position + Vector2(13.0, 3.0), Color(0.56, 0.92, 0.98, 1.0), 2.0)
		LdtkMap.FLAG_DOOR:
			draw_rect(rect, Color(0.32, 0.22, 0.14, 1.0), true)
			draw_rect(rect, Color(0.66, 0.48, 0.28, 1.0), false, 1.0)
		_:
			var floor_col := Color(0.20, 0.21, 0.24, 1.0) if checker else Color(0.18, 0.19, 0.22, 1.0)
			draw_rect(rect, floor_col, true)
			draw_rect(rect, Color(0.14, 0.15, 0.18, 0.65), false, 1.0)


func _cell_center(cell: Vector2i) -> Vector2:
	return Vector2(float(cell.x) * float(TILE_SIZE) + 8.0, float(cell.y) * float(TILE_SIZE) + 8.0)
