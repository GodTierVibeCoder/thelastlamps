extends GutTest
## Headless GUT tests validating the Aseprite spritesheet loader and LDtk map parser pipelines.


func test_aseprite_sheet_loads_greybox_unit_metadata_and_png() -> void:
	var sheet := AsepriteSheet.new()
	assert_true(
		sheet.load_from_file("res://assets/sprites/greybox_unit.json"),
		"Expected greybox_unit.json to parse cleanly: %s" % str(sheet.load_errors)
	)
	assert_eq(sheet.get_frame_count(), 4)
	assert_eq(sheet.sheet_size, Vector2i(64, 24))
	assert_eq(sheet.image_path, "res://assets/sprites/greybox_unit.png")
	assert_true(sheet.has_image_file(), "Companion exported PNG must exist beside JSON metadata")

	var f0 := sheet.get_frame(0)
	assert_eq(f0["rect"], Rect2i(0, 0, 16, 24))
	assert_eq(int(f0["duration_ms"]), 250)

	assert_true(sheet.has_tag("idle"))
	assert_true(sheet.has_tag("alert"))
	assert_eq(sheet.get_tag_frames("idle").size(), 2)
	assert_eq(sheet.get_tag_duration_ms("idle"), 500)
	assert_eq(sheet.get_tag_duration_ms("alert"), 300)

	# Eye origin slice anchor: bounds (6,5,4,2) + pivot (2,1) = (8,6)
	assert_eq(sheet.get_slice_anchor("eye_origin", 0), Vector2i(8, 6))


func test_aseprite_sheet_supports_json_hash_and_pingpong_tags() -> void:
	var hash_data := {
		"frames": {
			"unit_0": {"frame": {"x": 0, "y": 0, "w": 16, "h": 16}, "duration": 100},
			"unit_1": {"frame": {"x": 16, "y": 0, "w": 16, "h": 16}, "duration": 100},
			"unit_2": {"frame": {"x": 32, "y": 0, "w": 16, "h": 16}, "duration": 100},
		},
		"meta": {
			"image": "unit.png",
			"size": {"w": 48, "h": 16},
			"frameTags": [
				{"name": "pulse", "from": 0, "to": 2, "direction": "pingpong"},
				{"name": "rev", "from": 0, "to": 2, "direction": "reverse"},
			],
		},
	}
	var sheet := AsepriteSheet.new()
	assert_true(sheet.load_from_dict(hash_data, "res://assets/sprites/unit.json"))
	assert_eq(sheet.get_frame_count(), 3)

	var pingpong := sheet.get_tag_frames("pulse")
	assert_eq(pingpong.size(), 4, "Pingpong over 0..2 should yield frames [0, 1, 2, 1]")
	assert_eq(int(pingpong[3]["index"]), 1)

	var rev := sheet.get_tag_frames("rev")
	assert_eq(int(rev[0]["index"]), 2)
	assert_eq(int(rev[2]["index"]), 0)


func test_aseprite_sprite_frames_builds_godot_resource_from_png() -> void:
	var sheet := AsepriteSheet.new()
	assert_true(sheet.load_from_file("res://assets/sprites/greybox_unit.json"))

	var img := Image.load_from_file(ProjectSettings.globalize_path(sheet.image_path))
	assert_not_null(img, "greybox_unit.png must load as a valid PNG Image")
	assert_eq(img.get_width(), 64)
	assert_eq(img.get_height(), 24)

	var tex := ImageTexture.create_from_image(img)
	var sf := AsepriteSpriteFrames.build(sheet, tex)
	assert_true(sf.has_animation("idle"))
	assert_true(sf.has_animation("alert"))
	assert_eq(sf.get_frame_count("idle"), 2)
	assert_eq(sf.get_frame_count("alert"), 2)


func test_ldtk_map_loads_zone0_starter_floor_flags_and_entities() -> void:
	var ldtk := LdtkMap.new()
	assert_true(
		ldtk.load_from_file("res://assets/maps/zone0_dry_sluices_greybox.ldtk"),
		"Expected starter .ldtk map to parse cleanly: %s" % str(ldtk.load_errors)
	)
	assert_eq(ldtk.default_grid_size, 16)
	assert_eq(ldtk.get_room_ids(), ["ROOM_01_LOCK_GATE", "ROOM_02_EAST_SLUICE"])

	# Verify all 6 shared sensory tile flags from WORLD_BIBLE.md exist across the starter rooms
	assert_true(ldtk.has_tile_flag("ROOM_01_LOCK_GATE", Vector2i(2, 3), LdtkMap.FLAG_FOG))
	assert_true(ldtk.has_tile_flag("ROOM_01_LOCK_GATE", Vector2i(6, 4), LdtkMap.FLAG_WATER))
	assert_true(ldtk.has_tile_flag("ROOM_01_LOCK_GATE", Vector2i(6, 6), LdtkMap.FLAG_TUBE_LINK))
	assert_true(ldtk.has_tile_flag("ROOM_01_LOCK_GATE", Vector2i(1, 7), LdtkMap.FLAG_DAMP_WALL))
	assert_true(ldtk.has_tile_flag("ROOM_01_LOCK_GATE", Vector2i(7, 1), LdtkMap.FLAG_MIRROR))
	assert_true(ldtk.has_tile_flag("ROOM_02_EAST_SLUICE", Vector2i(3, 1), LdtkMap.FLAG_BEAM_SWEEP))

	# Verify entity lookup matches companions.json SPAWN_NORTH_GATE and shop vendor THE_FACTOR
	var spawn := ldtk.find_entity_by_field("spawn_id", "SPAWN_NORTH_GATE")
	assert_eq(String(spawn.get("room_id", "")), "ROOM_01_LOCK_GATE")
	assert_eq(spawn["entity"]["grid"], Vector2i(2, 1))

	var alcove := ldtk.find_entity_by_field("vendor_id", "THE_FACTOR")
	assert_eq(String(alcove.get("room_id", "")), "ROOM_02_EAST_SLUICE")

	var doors := ldtk.get_entities("ROOM_01_LOCK_GATE", "Doorway")
	assert_eq(doors.size(), 1)
	assert_eq(String(doors[0]["fields"]["target_room_id"]), "ROOM_02_EAST_SLUICE")


func test_ldtk_los_fog_range_mirror_bounce_and_wall_occluders() -> void:
	var ldtk := LdtkMap.new()
	assert_true(ldtk.load_from_file("res://assets/maps/zone0_dry_sluices_greybox.ldtk"))

	# Wall at (4,1) blocks direct LOS from (2,1) to (5,1)
	var wall_los := ldtk.has_line_of_sight("ROOM_01_LOCK_GATE", Vector2i(2, 1), Vector2i(5, 1))
	assert_false(bool(wall_los["clear"]))
	assert_eq(String(wall_los["blocked_by"]), LdtkMap.FLAG_WALL)

	# Fog at (2,3) caps LOS range to 3 tiles: distance 2 passes, distance 5 is blocked by TILE_FOG
	var short_fog := ldtk.has_line_of_sight("ROOM_01_LOCK_GATE", Vector2i(1, 3), Vector2i(3, 3), 12, 3)
	assert_true(bool(short_fog["clear"]))
	assert_true(bool(short_fog["passed_fog"]))

	var long_fog := ldtk.has_line_of_sight("ROOM_01_LOCK_GATE", Vector2i(1, 3), Vector2i(6, 3), 12, 3)
	assert_false(bool(long_fog["clear"]))
	assert_eq(String(long_fog["blocked_by"]), LdtkMap.FLAG_FOG)

	# 90-degree mirror Gaze bounce: watcher (5,1) -> TILE_MIRROR (7,1) -> enemy at (7,5)
	assert_true(
		ldtk.can_bounce_gaze_via_mirror("ROOM_01_LOCK_GATE", Vector2i(5, 1), Vector2i(7, 1), Vector2i(7, 5)),
		"Orthogonal sightlines meeting at TILE_MIRROR must allow 90-degree Gaze bounce"
	)
	assert_false(
		ldtk.can_bounce_gaze_via_mirror("ROOM_01_LOCK_GATE", Vector2i(5, 1), Vector2i(6, 1), Vector2i(6, 5)),
		"Non-mirror tile must not allow Gaze bounce"
	)

	# Wall occluder rects extracted in 16px coordinates (top row merges all 10 wall cells into 160x16 rect)
	var rects := ldtk.extract_wall_rects("ROOM_01_LOCK_GATE")
	assert_gt(rects.size(), 0)
	assert_eq(rects[0], Rect2i(0, 0, 160, 16), "Contiguous wall row should merge into single LightOccluder2D rect")
