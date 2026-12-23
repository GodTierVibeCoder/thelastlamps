class_name CampDioramaView
extends Control
## Atmospheric 460x92 pixel-art Blackout Camp diorama inside the damp Lock-Keeper's Booth.
## Renders stone canal masonry, dark exit archway, center shuttered oil lantern on a wooden crate,
## dynamic COLD_CAMP vs SHUTTERED_LIGHT volumetric lighting, diegetic archway threat eyes on noise/leaks,
## and live Aseprite pixel-art party sprites dynamically posed around camp (watch, pair_watch, sleep_rested, light_doze).

const DIORAMA_SIZE := Vector2(460.0, 92.0)
const CAMP_SHEET_PATH := "res://assets/sprites/camp_party_sheet.json"

var camp_sheet: AsepriteSheet
var camp_frames: SpriteFrames

var posture: String = CampState.POSTURE_COLD_CAMP
var camp_noise: int = 0
var exposure_gained: int = 0
var leaked_intel_threat: bool = false
var room_display_name: String = "LOCK-KEEPER'S BOOTH"

var _unit_sprites: Dictionary = {} # unit_id -> {sprite: AnimatedSprite2D, label: Label, pose: String}
var _flicker_time: float = 0.0
var _label_theme: Theme


func _ready() -> void:
	custom_minimum_size = DIORAMA_SIZE
	size = DIORAMA_SIZE
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label_theme = Theme.new()
	_label_theme.default_font_size = 7
	_load_camp_sprites()


func _process(delta: float) -> void:
	_flicker_time += delta
	if visible and posture == CampState.POSTURE_SHUTTERED_LIGHT:
		queue_redraw()


func _load_camp_sprites() -> void:
	camp_sheet = AsepriteSheet.new()
	if not camp_sheet.load_from_file(CAMP_SHEET_PATH):
		return
	var abs_png := ProjectSettings.globalize_path(camp_sheet.image_path)
	if not FileAccess.file_exists(abs_png):
		return
	var img := Image.load_from_file(abs_png)
	if img == null:
		return
	var tex := ImageTexture.create_from_image(img)
	camp_frames = AsepriteSpriteFrames.build(camp_sheet, tex, true)


func update_diorama(
	exp_state: ExplorationState,
	camp_state: CampState,
	room_name: String = "LOCK-KEEPER'S BOOTH"
) -> void:
	if exp_state == null or camp_state == null:
		return
	posture = camp_state.posture
	camp_noise = camp_state.camp_noise
	exposure_gained = camp_state.exposure_gained
	room_display_name = room_name.to_upper()
	leaked_intel_threat = (
		exp_state.has_sold_intel(SpeculatorShop.INTEL_HAGGLE_CAMP_LEAK)
		or exp_state.has_sold_intel("RIVAL_CAMP_COORDINATES")
	)

	var watch_slots: Array[Vector2] = [Vector2(314.0, 56.0), Vector2(254.0, 58.0), Vector2(138.0, 58.0)]
	var pair_slots: Array[Vector2] = [Vector2(258.0, 58.0), Vector2(318.0, 58.0), Vector2(142.0, 60.0)]
	var sleep_slots: Array[Vector2] = [Vector2(66.0, 62.0), Vector2(134.0, 64.0), Vector2(266.0, 64.0)]
	var w_idx := 0
	var p_idx := 0
	var s_idx := 0

	var is_lit := (posture == CampState.POSTURE_SHUTTERED_LIGHT)
	var watchman_is_protag := (
		String(camp_state.watch_roster.get(exp_state.protagonist_id, "")) == CampState.ROLE_SOLO_WATCH
		or String(camp_state.watch_roster.get(exp_state.protagonist_id, "")) == CampState.ROLE_PAIRED_WATCH
	)

	for i in range(exp_state.party_order.size()):
		var uid := exp_state.party_order[i]
		var holder := _ensure_unit_sprite(uid, i)
		var sprite: AnimatedSprite2D = holder["sprite"]
		var lbl: Label = holder["label"]

		var role := String(camp_state.watch_roster.get(uid, CampState.ROLE_SLEEP))
		var outcome := String(camp_state.sleep_outcomes.get(uid, ""))
		var psych := exp_state.psychology.get_profile(uid)
		var high_doubt := false
		if psych != null and watchman_is_protag and uid != exp_state.protagonist_id:
			high_doubt = (
				psych.doubt_hidden >= CompanionPsychology.DOUBT_VERIFY_THRESHOLD
				or psych.has_doubt_state(CompanionPsychology.STATE_MANDATORY_VERIFICATION)
				or psych.has_doubt_state(CompanionPsychology.STATE_BLUFF_REFUSAL)
			)

		var pose := "sleep_rested"
		var pos := Vector2(120.0, 62.0)
		var tag := "SLEEP"
		match role:
			CampState.ROLE_SOLO_WATCH:
				pose = "watch"
				pos = watch_slots[w_idx % watch_slots.size()]
				w_idx += 1
				tag = "WATCH"
			CampState.ROLE_PAIRED_WATCH:
				pose = "pair_watch"
				pos = pair_slots[p_idx % pair_slots.size()]
				p_idx += 1
				tag = "PAIR"
			_:
				pos = sleep_slots[s_idx % sleep_slots.size()]
				s_idx += 1
				if outcome == "LIGHT_DOZE" or (outcome.is_empty() and high_doubt):
					pose = "light_doze"
					tag = "DOZE"
				else:
					pose = "sleep_rested"
					tag = "RESTED" if outcome == "RESTED_SLEEP" else "SLEEP"

		holder["pose"] = pose
		if sprite != null:
			sprite.position = pos
			sprite.play(pose)
			# Dynamic lighting tint: warm golden rim in SHUTTERED_LIGHT, cold moonlit slate in COLD_CAMP
			var base_tint := _unit_base_tint(uid)
			var light_mult := Color(1.06, 0.96, 0.80, 1.0) if is_lit else Color(0.62, 0.70, 0.84, 1.0)
			sprite.modulate = Color(
				minf(1.0, base_tint.r * light_mult.r),
				minf(1.0, base_tint.g * light_mult.g),
				minf(1.0, base_tint.b * light_mult.b),
				1.0
			)
			# Left-of-lantern sleepers face lantern; right watchers face dark archway!
			sprite.flip_h = (pose == "light_doze" and pos.x > 210.0)

		lbl.text = "%s (%s)" % [_short_unit(uid), tag]
		lbl.position = Vector2(round(pos.x - 32.0), round(pos.y + 16.0))
		lbl.size = Vector2(64.0, 10.0)
		lbl.set_deferred("size", Vector2(64.0, 10.0))
		lbl.modulate = Color(0.96, 0.86, 0.56, 1.0) if is_lit else Color(0.72, 0.80, 0.92, 0.95)

	queue_redraw()


func get_character_pose(unit_id: String) -> String:
	if _unit_sprites.has(unit_id):
		return String(_unit_sprites[unit_id].get("pose", ""))
	return ""


func _ensure_unit_sprite(uid: String, idx: int) -> Dictionary:
	if _unit_sprites.has(uid):
		return _unit_sprites[uid]
	var sprite: AnimatedSprite2D = null
	if camp_frames != null:
		sprite = AnimatedSprite2D.new()
		sprite.sprite_frames = camp_frames
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.scale = Vector2(1.25, 1.25)
		sprite.z_index = 2 + idx
		add_child(sprite)

	var lbl := Label.new()
	lbl.theme = _label_theme
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.z_index = 6
	add_child(lbl)

	var holder := {"sprite": sprite, "label": lbl, "pose": "sleep_rested"}
	_unit_sprites[uid] = holder
	return holder


func _unit_base_tint(uid: String) -> Color:
	match uid:
		"PROTAGONIST":
			return Color(1.0, 0.94, 0.84, 1.0)
		"COMPANION_A":
			return Color(0.84, 0.94, 0.84, 1.0)
		"COMPANION_B":
			return Color(0.90, 0.84, 0.96, 1.0)
		_:
			return Color(0.92, 0.92, 0.92, 1.0)


func _short_unit(uid: String) -> String:
	match uid:
		"PROTAGONIST":
			return "PROTAG"
		"COMPANION_A":
			return "COMP_A"
		"COMPANION_B":
			return "COMP_B"
		_:
			return uid.left(6)


func _draw() -> void:
	var w := size.x
	var h := size.y
	var is_lit := (posture == CampState.POSTURE_SHUTTERED_LIGHT)
	var flicker := sin(_flicker_time * 7.0) * 2.5

	# 1. Back masonry wall (damp Tampion canal stone booth)
	var wall_col := Color(0.11, 0.10, 0.12, 1.0) if is_lit else Color(0.06, 0.08, 0.12, 1.0)
	draw_rect(Rect2(0.0, 0.0, w, 62.0), wall_col, true)

	# Brick mortar lines & damp moss blocks
	var brick_line := Color(0.18, 0.16, 0.17, 0.70) if is_lit else Color(0.10, 0.13, 0.19, 0.70)
	for row in range(5):
		var by := float(row) * 12.0 + 10.0
		draw_line(Vector2(0.0, by), Vector2(342.0, by), brick_line, 1.0)
		var offset := 14.0 if (row % 2 == 0) else 0.0
		for bx in range(0, 340, 28):
			draw_line(Vector2(float(bx) + offset, by - 12.0), Vector2(float(bx) + offset, by), brick_line, 1.0)

	# Damp green-slate canal seepage near floor seam
	draw_rect(Rect2(0.0, 52.0, 344.0, 10.0), Color(0.08, 0.14, 0.13, 0.55), true)

	# Upper stone ventilation grate on left (casts faint cold moonlit shaft in COLD_CAMP)
	draw_rect(Rect2(44.0, 8.0, 36.0, 16.0), Color(0.03, 0.05, 0.09, 1.0), true)
	draw_rect(Rect2(44.0, 8.0, 36.0, 16.0), Color(0.24, 0.28, 0.34, 1.0), false, 1.0)
	for gx in [53.0, 62.0, 71.0]:
		draw_line(Vector2(gx, 8.0), Vector2(gx, 24.0), Color(0.20, 0.24, 0.30, 1.0), 1.0)

	# Subtle moonbeam shaft from grate
	var moon_poly := PackedVector2Array([
		Vector2(46.0, 24.0),
		Vector2(78.0, 24.0),
		Vector2(118.0, 78.0),
		Vector2(28.0, 78.0),
	])
	draw_colored_polygon(moon_poly, Color(0.38, 0.52, 0.72, 0.06 if is_lit else 0.11))

	# 2. Dark arched canal exit doorway on right (x = 346..444)
	draw_rect(Rect2(344.0, 6.0, 106.0, 58.0), Color(0.02, 0.03, 0.05, 1.0), true)
	draw_rect(Rect2(344.0, 6.0, 106.0, 58.0), Color(0.24, 0.22, 0.20, 1.0), false, 2.0)
	# Archway keystone lintel & shadow depth
	draw_rect(Rect2(340.0, 4.0, 114.0, 6.0), Color(0.18, 0.17, 0.19, 1.0), true)
	for bar_x in [362.0, 382.0, 402.0, 422.0]:
		draw_line(Vector2(bar_x, 10.0), Vector2(bar_x, 22.0), Color(0.16, 0.17, 0.20, 0.85), 1.0)

	# 3. Wet flagstone floor (y = 62..92)
	var floor_col := Color(0.14, 0.13, 0.14, 1.0) if is_lit else Color(0.07, 0.09, 0.13, 1.0)
	draw_rect(Rect2(0.0, 62.0, w, h - 62.0), floor_col, true)
	draw_line(Vector2(0.0, 62.0), Vector2(w, 62.0), Color(0.26, 0.24, 0.22, 0.80), 1.0)
	for fy in [72.0, 82.0]:
		draw_line(Vector2(0.0, fy), Vector2(w, fy), Color(0.05, 0.06, 0.08, 0.65), 1.0)
	for fx in range(18, int(w), 34):
		draw_line(Vector2(float(fx), 62.0), Vector2(float(fx) - 8.0, h), Color(0.05, 0.06, 0.08, 0.50), 1.0)

	# Wet canal puddle reflection near doorway
	draw_rect(Rect2(348.0, 68.0, 96.0, 14.0), Color(0.05, 0.12, 0.18, 0.72), true)
	draw_line(Vector2(358.0, 74.0), Vector2(414.0, 74.0), Color(0.22, 0.36, 0.48, 0.45), 1.0)

	# 4. Center Camp Supplies & Shuttered Lantern (x = 204, y = 58)
	# Wooden Probate crate & rolled oilskin tarp
	draw_rect(Rect2(190.0, 56.0, 28.0, 16.0), Color(0.24, 0.17, 0.11, 1.0), true)
	draw_rect(Rect2(190.0, 56.0, 28.0, 16.0), Color(0.12, 0.08, 0.05, 1.0), false, 1.0)
	draw_line(Vector2(190.0, 64.0), Vector2(218.0, 64.0), Color(0.15, 0.10, 0.06, 1.0), 1.0)
	# Iron ration kettle beside crate
	draw_rect(Rect2(174.0, 64.0, 10.0, 8.0), Color(0.16, 0.17, 0.20, 1.0), true)
	draw_rect(Rect2(176.0, 62.0, 6.0, 2.0), Color(0.46, 0.40, 0.26, 1.0), true)

	# Shuttered Tin Lantern perched on crate (center at 204, 49)
	var lamp_pos := Vector2(204.0, 49.0)
	if is_lit:
		# Octopath-style layered volumetric warm amber camp glow!
		draw_circle(lamp_pos, 118.0 + flicker, Color(0.95, 0.64, 0.22, 0.07))
		draw_circle(lamp_pos, 72.0 + flicker * 0.7, Color(0.98, 0.74, 0.28, 0.12))
		draw_circle(lamp_pos, 34.0 + flicker * 0.4, Color(1.0, 0.86, 0.44, 0.20))
		# Warm light bounce on wet flagstones
		var floor_glow := PackedVector2Array([
			Vector2(110.0, 74.0),
			Vector2(298.0, 74.0),
			Vector2(268.0, 62.0),
			Vector2(140.0, 62.0),
		])
		draw_colored_polygon(floor_glow, Color(0.98, 0.72, 0.26, 0.13))
		# Exposure leak highlight along doorway edge!
		draw_line(Vector2(345.0, 8.0), Vector2(345.0, 62.0), Color(0.98, 0.66, 0.24, 0.55), 2.0)

	# Lantern housing & glass core
	draw_rect(Rect2(199.0, 43.0, 10.0, 13.0), Color(0.14, 0.13, 0.12, 1.0), true)
	draw_rect(Rect2(198.0, 41.0, 12.0, 3.0), Color(0.56, 0.46, 0.26, 1.0), true) # Brass hood
	var core_col := Color(1.0, 0.90, 0.48, 1.0) if is_lit else Color(0.24, 0.28, 0.36, 0.85)
	draw_rect(Rect2(201.0, 46.0, 6.0, 7.0), core_col, true)
	if not is_lit:
		# Closed shutter slats over dark glass
		draw_line(Vector2(201.0, 48.0), Vector2(207.0, 48.0), Color(0.10, 0.11, 0.14, 1.0), 1.0)
		draw_line(Vector2(201.0, 51.0), Vector2(207.0, 51.0), Color(0.10, 0.11, 0.14, 1.0), 1.0)

	# 5. Diegetic Archway Threat Tells (Noise ripples / Watching eyes if leaked or loud!)
	if camp_noise >= 2 or leaked_intel_threat:
		var eye_col := Color(0.96, 0.26, 0.26, 0.92) if leaked_intel_threat else Color(0.96, 0.72, 0.30, 0.78)
		draw_rect(Rect2(392.0, 34.0, 2.0, 2.0), eye_col, true)
		draw_rect(Rect2(398.0, 34.0, 2.0, 2.0), eye_col, true)
		draw_arc(Vector2(396.0, 36.0), 14.0, 0.0, TAU, 18, Color(eye_col.r, eye_col.g, eye_col.b, 0.35), 1.0)

	# 6. Diegetic environment stamp (top-left of diorama)
	var font := ThemeDB.fallback_font
	if font != null:
		var mode_tag := "SHUTTERED LAMP (+RECOVERY, +EXP)" if is_lit else "COLD CAMP (ZERO LIGHT LEAK)"
		var tag_col := Color(0.98, 0.84, 0.46, 0.92) if is_lit else Color(0.64, 0.78, 0.94, 0.90)
		draw_string(font, Vector2(6.0, 11.0), "%s // %s" % [room_display_name, mode_tag], HORIZONTAL_ALIGNMENT_LEFT, -1, 7, tag_col)
		if leaked_intel_threat:
			draw_string(font, Vector2(348.0, 58.0), "!WATCHED!", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(0.98, 0.34, 0.34, 0.95))

	# Outer thin brass inner-frame
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.46, 0.38, 0.24, 0.90), false, 1.0)
