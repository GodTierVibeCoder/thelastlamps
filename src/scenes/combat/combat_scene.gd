class_name CombatScene
extends Control
## Phase 2 480x270 Over-the-Shoulder Combat Preview HUD (Option A: Fear & Hunger x Octopath Lighting).
##   - Left 280x236 Stage: Flooded dark stone canal with volumetric lantern Gaze cones,
##     looming front-facing enemies with Optical Focus/Defocus 2D shader, and foreground party backs
##     that turn their heads toward their Gaze targets or glance back at Protagonist.
##   - Bottom-Left 280x34 Action Bar: Protagonist action, Total Silence, Reset, deterministic hover
##     log, and diegetic Companion Tells (strictly zero numeric Sanity/Nerve/Doubt bars).
##   - Right 200x270 Physical Parchment 6-Slot Codebook Index Card: Zero-scroll ruled card pinned
##     by a brass tack with red underlines, crimson Ear/Eye wax seals, graphite pencil fog,
##     TIGHT/BROAD toggles, purple Bluff Key wax seal, and perforated tear-off Passphrase Stubs.

signal encounter_finished(outcome: Dictionary)

const VIEWPORT_SIZE := Vector2(480.0, 270.0)
const STAGE_RECT := Rect2(0.0, 0.0, 280.0, 236.0)
const BOTTOM_RECT := Rect2(0.0, 236.0, 280.0, 34.0)
const LEDGER_RECT := Rect2(280.0, 0.0, 200.0, 270.0)

const DEFOCUS_SHADER_PATH := "res://src/shaders/optical_defocus.gdshader"

const INK_COLOR_BLACK := Color(0.14, 0.12, 0.10, 1.0)
const INK_COLOR_RED := Color(0.68, 0.12, 0.14, 1.0)
const INK_COLOR_BURNED := Color(0.76, 0.08, 0.12, 1.0)
const INK_COLOR_FOG := Color(0.38, 0.37, 0.35, 0.92)

const ARENA_POSITIONS := {
	"STALKER_01": Vector2(58.0, 98.0),
	"LISTENER_01": Vector2(140.0, 92.0),
	"STALKER_02": Vector2(222.0, 98.0),
	"COMPANION_A": Vector2(54.0, 182.0),
	"PROTAGONIST": Vector2(140.0, 184.0),
	"COMPANION_B": Vector2(226.0, 182.0),
	"LANE_REAR": Vector2(140.0, 226.0),
}

var engine: CombatEngine
var party_sheet: AsepriteSheet
var party_frames: SpriteFrames
var slip_sheet: AsepriteSheet
var slip_frames: SpriteFrames
var bell_sheet: AsepriteSheet
var bell_frames: SpriteFrames
var avatar_sheet: AsepriteSheet
var avatar_frames: SpriteFrames
var stub_sheet: AsepriteSheet
var stub_frames: SpriteFrames
var defocus_shader: Shader

var active_arena_positions: Dictionary = ARENA_POSITIONS.duplicate()
var active_avatar_id: String = ""
var _pending_naming_avatar_id: String = ""

var live_encounter_mode: bool = false
var live_encounter_meta: Dictionary = {}
var _encounter_resolved: bool = false
var _pending_outcome_type: String = ""

var selected_watcher_id: String = "PROTAGONIST"
var selected_ally_id: String = "COMPANION_A"
var selected_enemy_target_id: String = "STALKER_01"
var protagonist_action_slot: String = "HOLD"
var active_hover_command: Dictionary = {}
var last_turn_summary: String = "Hover Codebook to preview Sight/Sound risks."
var last_turn_result: Dictionary = {}

# UI & Stage references
var stage_panel: Panel
var _stage_tokens_root: Control
var canal_backdrop: CanalBackdrop
var gaze_overlay: GazeOverlay
var ledger_panel: Control
var card_decor: CodebookCardDecor
var bottom_bar: Panel

var top_turn_label: Label
var top_exposure_label: Label
var top_deck_label: Label
var avatar_banner_label: Label
var naming_btn: Button

var ally_selector_btn: Button
var protag_action_btn: Button
var silence_btn: Button
var gamble_btn: Button
var reset_btn: Button
var flee_btn: Button
var bluff_key_btn: Button
var bluff_shout_btn: Button
var roll_tray_overlay: RollTrayOverlay
var outcome_panel: Panel
var outcome_title_label: Label
var outcome_body_label: Label
var outcome_btn_primary: Button
var outcome_btn_secondary: Button
var log_line_label: Label
var hover_status_label: Label
var companion_tells_label: Label
var pass_stub_labels: Array[Label] = []

var slot_widgets: Dictionary = {}   # slot_id -> widget dict
var unit_widgets: Dictionary = {}   # unit_id -> {root, sprite, shader_mat, button, name_label, status_label}
var _shader_time: float = 0.0
var _paper_theme: Theme
var _dark_theme: Theme


func _ready() -> void:
	custom_minimum_size = VIEWPORT_SIZE
	size = VIEWPORT_SIZE
	_build_themes()
	_load_stage_assets()
	_build_ui_layout()
	setup_vertical_slice_encounter({"demo_fog_tool_for_comp_b": true})


func _process(delta: float) -> void:
	_shader_time += delta
	for uid in unit_widgets.keys():
		var mat: ShaderMaterial = unit_widgets[uid].get("shader_mat", null)
		if mat != null:
			mat.set_shader_parameter("time_sec", _shader_time)


func setup_vertical_slice_encounter(options: Dictionary = {}) -> void:
	DataLoader.ensure_loaded()
	live_encounter_mode = false
	live_encounter_meta = {}
	_encounter_resolved = false
	_pending_outcome_type = ""
	if outcome_panel != null:
		outcome_panel.visible = false
	active_avatar_id = ""
	_pending_naming_avatar_id = ""
	var deck_id := String(options.get("deck_id", "BENCH_MARK_CANT"))
	var state := CombatState.new()
	state.district_id = "ZONE_0_DRY_SLUICES"
	state.room_id = "VERTICAL_SLICE_ARENA"
	state.codebook = CodebookLedger.new(DataLoader.get_dialect_deck(deck_id), "PROTAGONIST", 3)

	var protag := CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true, CombatUnit.LANE_FRONT)
	var comp_a := CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false, CombatUnit.LANE_FRONT)
	var comp_b := CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false, CombatUnit.LANE_REAR)
	state.add_unit(protag)
	state.add_unit(comp_a)
	state.add_unit(comp_b)

	var slip_profile := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)
	var listener_profile := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SOUND_SENSITIVE)
	state.add_unit(CombatUnit.create_enemy("STALKER_01", slip_profile, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_enemy("STALKER_02", slip_profile, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_enemy("LISTENER_01", listener_profile, CombatUnit.LANE_MID))

	# Baseline Gaze locks: both Slips pinned & focused; COMPANION_B covers STALKER_01.
	state.gaze_graph.set_gaze(protag, "STALKER_01")
	state.gaze_graph.set_gaze(comp_a, "STALKER_02")
	state.gaze_graph.set_gaze(comp_b, "STALKER_01")

	if bool(options.get("demo_fog_tool_for_comp_b", false)):
		state.codebook.add_fog_for_unit(CodebookLedger.SLOT_TOOL, "COMPANION_B")

	if bool(options.get("fog_hold_for_comp_a", false)):
		state.codebook.add_fog_for_unit(CodebookLedger.SLOT_HOLD, "COMPANION_A")

	if bool(options.get("tunnel_vision_comp_a", false)):
		comp_a.add_nerve_state("TUNNEL_VISION")

	EventLog.clear()
	engine = CombatEngine.new(state, EventLog.logger, D20Resolver.new(42))
	selected_watcher_id = "PROTAGONIST"
	selected_ally_id = "COMPANION_A"
	selected_enemy_target_id = "STALKER_01"
	active_hover_command = {}
	last_turn_result = {}
	last_turn_summary = "T1: Both Slips in focus. Hover Codebook or click units."
	_rebuild_stage_tokens_from_state()
	_refresh_all()


func setup_avatar_boss_encounter(avatar_id: String, campaign: CampaignState = null) -> void:
	DataLoader.ensure_loaded()
	live_encounter_mode = false
	live_encounter_meta = {}
	_encounter_resolved = false
	_pending_outcome_type = ""
	if outcome_panel != null:
		outcome_panel.visible = false
	active_avatar_id = avatar_id
	_pending_naming_avatar_id = ""

	var active_camp := campaign
	if active_camp == null:
		active_camp = CampaignState.new(DataLoader.store, EventLog.logger)
		active_camp.start_new_run("TESSA", "CLARA")
		active_camp.learn_mortal_name(avatar_id)

	var escorts: Array[String] = []
	match avatar_id:
		AvatarBossAI.AVATAR_PARHELION:
			escorts = ["SLIP_STALKER"]
		AvatarBossAI.AVATAR_CAST_TONGUE:
			escorts = ["BELL_EAR_LISTENER"]
		AvatarBossAI.AVATAR_RED_INDENTURE:
			escorts = ["STUB_WALKER_MIMIC"]
		AvatarBossAI.AVATAR_OVERGRAFT:
			escorts = ["SLIP_STALKER"]

	var state := active_camp.build_avatar_combat_state(avatar_id, escorts)
	# Default opening Gaze locks: bounce mirror on Parhelion, pin escort Slip!
	var escort_id := state.enemy_order[1] if state.enemy_order.size() > 1 else avatar_id
	for i in range(state.party_order.size()):
		var u := state.get_unit(state.party_order[i])
		if u == null or u.is_blind or u.base_gaze_locks <= 0:
			continue
		if i == 0:
			state.gaze_graph.set_gaze(u, avatar_id, 0, avatar_id == AvatarBossAI.AVATAR_PARHELION)
		else:
			state.gaze_graph.set_gaze(u, escort_id, 0, false)

	EventLog.clear()
	engine = CombatEngine.new(state, EventLog.logger, D20Resolver.new(604))
	selected_watcher_id = state.protagonist_id
	var comps := state.get_living_companions()
	selected_ally_id = comps[0].unit_id if not comps.is_empty() else state.protagonist_id
	selected_enemy_target_id = avatar_id
	active_hover_command = {}
	last_turn_result = {}
	var av_prof := DataLoader.get_rival_avatar(avatar_id)
	last_turn_summary = "AVATAR: %s (%s). Use [NAME!] to disrupt phase." % [
		String(av_prof.get("liturgy_title", avatar_id)),
		String(av_prof.get("street_name", "")),
	]
	_rebuild_stage_tokens_from_state()
	_refresh_all()


func setup_live_encounter(
	combat_state: CombatState,
	metadata: Dictionary = {},
	event_logger: EventLogger = null
) -> void:
	DataLoader.ensure_loaded()
	live_encounter_mode = true
	live_encounter_meta = metadata.duplicate(true)
	_encounter_resolved = false
	_pending_outcome_type = ""
	if outcome_panel != null:
		outcome_panel.visible = false
	_pending_naming_avatar_id = ""

	active_avatar_id = String(metadata.get("boss_avatar_id", ""))
	if active_avatar_id.is_empty():
		for eid in combat_state.enemy_order:
			var eu := combat_state.get_unit(eid)
			if eu != null and eu.archetype == CombatUnit.ARCHETYPE_AVATAR:
				active_avatar_id = eid
				break

	var active_logger := event_logger if event_logger != null else EventLog.logger
	engine = CombatEngine.new(combat_state, active_logger, D20Resolver.new(700 + combat_state.turn))
	selected_watcher_id = combat_state.protagonist_id
	var comps := combat_state.get_living_companions()
	selected_ally_id = comps[0].unit_id if not comps.is_empty() else combat_state.protagonist_id
	var living_enemies := combat_state.get_living_enemies()
	selected_enemy_target_id = living_enemies[0].unit_id if not living_enemies.is_empty() else ""
	protagonist_action_slot = "BREAK"
	active_hover_command = {}
	last_turn_result = {}

	var handoff: Dictionary = metadata.get("handoff", {})
	if bool(handoff.get("is_zero_gaze_ambush", false)):
		last_turn_summary = "0-GAZE AMBUSH! Pin Slips immediately or FLEE (+2 EXP)!"
	elif int(handoff.get("pre_locked_count", 0)) > 0:
		last_turn_summary = "SCOUT BREACH: %d Gaze pre-locked%s!" % [
			int(handoff.get("pre_locked_count", 0)),
			" + Free Sign" if bool(handoff.get("free_sign_applied", false)) else "",
		]
	elif not active_avatar_id.is_empty():
		var av_prof := DataLoader.get_rival_avatar(active_avatar_id)
		last_turn_summary = "RIVAL AVATAR: %s. Use [NAME!] to break phase." % String(av_prof.get("liturgy_title", active_avatar_id))
	else:
		last_turn_summary = "LIVE ENGAGEMENT: Pin Sight threats; guard your voice."

	_rebuild_stage_tokens_from_state()
	_refresh_all()


func trigger_tactical_retreat() -> Dictionary:
	if engine == null or _encounter_resolved:
		return {"ok": false}
	_encounter_resolved = true
	var payload := {
		"outcome": EncounterBridge.OUTCOME_RETREAT,
		"combat_state": engine.state,
		"meta": live_encounter_meta.duplicate(true),
		"shatter_anchor": false,
		"defeat_action": "",
	}
	encounter_finished.emit(payload)
	return {"ok": true, "payload": payload}


func confirm_encounter_outcome(shatter_anchor: bool = false, defeat_action: String = "RELOAD_SAVE") -> Dictionary:
	if engine == null or _pending_outcome_type.is_empty() or _encounter_resolved:
		return {"ok": false}
	_encounter_resolved = true
	if outcome_panel != null:
		outcome_panel.visible = false
	var payload := {
		"outcome": _pending_outcome_type,
		"combat_state": engine.state,
		"meta": live_encounter_meta.duplicate(true),
		"shatter_anchor": shatter_anchor,
		"defeat_action": defeat_action,
	}
	encounter_finished.emit(payload)
	return {"ok": true, "payload": payload}


func set_selected_ally(ally_id: String) -> void:
	if engine != null and engine.state.get_unit(ally_id) != null:
		selected_ally_id = ally_id
		_refresh_all()


func assign_gaze_lock(watcher_id: String, target_id: String) -> Dictionary:
	if engine == null:
		return {"ok": false}
	var watcher := engine.state.get_unit(watcher_id)
	var res := engine.state.gaze_graph.set_gaze(watcher, target_id, 0, false, true)
	if bool(res.get("ok", false)):
		last_turn_summary = "GAZE: %s -> %s" % [_short_label(watcher_id), _short_label(target_id)]
	else:
		last_turn_summary = "GAZE LOCKED: %s" % String(res.get("reason", ""))
	_refresh_all()
	return res


func toggle_slot_width(slot_id: String) -> String:
	if engine == null:
		return CodebookLedger.WIDTH_TIGHT
	var next := engine.state.codebook.toggle_sign_width(slot_id)
	_refresh_all()
	return next


func set_hover_command(command: Dictionary) -> Dictionary:
	active_hover_command = command.duplicate(true)
	var preview := _compute_current_preview()
	_refresh_stage_visuals(preview)
	return preview


func clear_hover_command() -> void:
	active_hover_command = {}
	_refresh_stage_visuals({})


func execute_command_turn(command: Dictionary) -> Dictionary:
	if engine == null or _encounter_resolved or not _pending_outcome_type.is_empty():
		return {}
	_ensure_living_targets()
	active_hover_command = {}
	var res := engine.resolve_turn({
		"protagonist_action": {
			"action": protagonist_action_slot,
			"target_id": selected_enemy_target_id,
		},
		"commands": [command],
	})
	last_turn_result = res
	last_turn_summary = _format_turn_summary(res)
	_ensure_living_targets()
	_check_encounter_end()
	_refresh_all()
	return res


func _ensure_living_targets() -> void:
	if engine == null:
		return
	var cur_e := engine.state.get_unit(selected_enemy_target_id)
	if cur_e == null or not cur_e.is_alive:
		var living_e := engine.state.get_living_enemies()
		if not living_e.is_empty():
			selected_enemy_target_id = living_e[0].unit_id
	var cur_a := engine.state.get_unit(selected_ally_id)
	if cur_a == null or not cur_a.is_alive:
		var living_c := engine.state.get_living_companions()
		if not living_c.is_empty():
			selected_ally_id = living_c[0].unit_id
		else:
			selected_ally_id = engine.state.protagonist_id


func _check_encounter_end() -> void:
	if engine == null or _encounter_resolved:
		return
	var living_e := engine.state.get_living_enemies()
	var living_p := engine.state.get_living_party()
	if living_e.is_empty():
		_pending_outcome_type = EncounterBridge.OUTCOME_VICTORY
		_show_outcome_panel(EncounterBridge.OUTCOME_VICTORY)
	elif living_p.is_empty():
		_pending_outcome_type = EncounterBridge.OUTCOME_DEFEAT
		_show_outcome_panel(EncounterBridge.OUTCOME_DEFEAT)


func get_enemy_focus_amount(enemy_id: String) -> float:
	if not unit_widgets.has(enemy_id):
		return 1.0
	var mat: ShaderMaterial = unit_widgets[enemy_id].get("shader_mat", null)
	if mat == null:
		return 1.0
	return float(mat.get_shader_parameter("focus_amount"))


func get_enemy_preview_blur(enemy_id: String) -> float:
	if not unit_widgets.has(enemy_id):
		return 0.0
	var mat: ShaderMaterial = unit_widgets[enemy_id].get("shader_mat", null)
	if mat == null:
		return 0.0
	return float(mat.get_shader_parameter("preview_blur"))


func get_party_pose_tag(unit_id: String) -> String:
	if not unit_widgets.has(unit_id):
		return ""
	var sprite: AnimatedSprite2D = unit_widgets[unit_id].get("sprite", null)
	return String(sprite.animation) if sprite != null else ""


func _compute_current_preview() -> Dictionary:
	if engine == null or active_hover_command.is_empty():
		return {}
	var preview := engine.preview_command(active_hover_command)
	preview["protagonist_id"] = engine.state.protagonist_id
	var listener_ids: Array[String] = []
	for eid in engine.bell_ear_ais.keys():
		var u := engine.state.get_unit(String(eid))
		if u != null and u.is_alive:
			listener_ids.append(String(eid))
	preview["listener_ids"] = listener_ids
	return preview


func _load_stage_assets() -> void:
	if ResourceLoader.exists(DEFOCUS_SHADER_PATH):
		defocus_shader = load(DEFOCUS_SHADER_PATH)

	party_sheet = _load_sheet("res://assets/sprites/party_back_sheet.json")
	party_frames = _build_frames(party_sheet)

	slip_sheet = _load_sheet("res://assets/sprites/slip_enemy_sheet.json")
	slip_frames = _build_frames(slip_sheet)

	bell_sheet = _load_sheet("res://assets/sprites/bell_ear_enemy_sheet.json")
	bell_frames = _build_frames(bell_sheet)

	avatar_sheet = _load_sheet("res://assets/sprites/avatar_bosses_sheet.json")
	avatar_frames = _build_frames(avatar_sheet)

	stub_sheet = _load_sheet("res://assets/sprites/stub_walker_sheet.json")
	stub_frames = _build_frames(stub_sheet)


func _load_sheet(json_path: String) -> AsepriteSheet:
	var s := AsepriteSheet.new()
	s.load_from_file(json_path)
	return s


func _build_frames(sheet: AsepriteSheet) -> SpriteFrames:
	if sheet == null or not sheet.is_loaded:
		return null
	var abs_png := ProjectSettings.globalize_path(sheet.image_path)
	if not FileAccess.file_exists(abs_png):
		return null
	var img := Image.load_from_file(abs_png)
	if img == null:
		return null
	var tex := ImageTexture.create_from_image(img)
	return AsepriteSpriteFrames.build(sheet, tex, true)


func _build_themes() -> void:
	# Dark iron theme for Canal stage & bottom bar
	_dark_theme = Theme.new()
	_dark_theme.default_font_size = 8
	_dark_theme.set_font_size("font_size", "Button", 7)
	_dark_theme.set_stylebox("normal", "Button", _btn_box(Color(0.16, 0.17, 0.20, 1.0), Color(0.42, 0.38, 0.32, 1.0)))
	_dark_theme.set_stylebox("hover", "Button", _btn_box(Color(0.26, 0.24, 0.20, 1.0), Color(0.94, 0.80, 0.44, 1.0)))
	_dark_theme.set_stylebox("pressed", "Button", _btn_box(Color(0.11, 0.11, 0.13, 1.0), Color(0.98, 0.86, 0.50, 1.0)))
	_dark_theme.set_stylebox("disabled", "Button", _btn_box(Color(0.11, 0.11, 0.13, 0.85), Color(0.24, 0.24, 0.26, 0.85)))
	_dark_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_dark_theme.set_color("font_color", "Button", Color(0.92, 0.88, 0.78, 1.0))
	_dark_theme.set_color("font_hover_color", "Button", Color(1.0, 0.94, 0.68, 1.0))
	_dark_theme.set_color("font_disabled_color", "Button", Color(0.45, 0.45, 0.48, 1.0))

	# Parchment ink theme for right-hand Probate Codebook Index Card
	_paper_theme = Theme.new()
	_paper_theme.default_font_size = 8
	_paper_theme.set_font_size("font_size", "Button", 7)
	_paper_theme.set_stylebox("normal", "Button", _btn_box(Color(0.76, 0.69, 0.56, 1.0), Color(0.42, 0.34, 0.24, 1.0)))
	_paper_theme.set_stylebox("hover", "Button", _btn_box(Color(0.92, 0.86, 0.72, 1.0), Color(0.68, 0.14, 0.14, 1.0)))
	_paper_theme.set_stylebox("pressed", "Button", _btn_box(Color(0.66, 0.58, 0.46, 1.0), Color(0.18, 0.14, 0.10, 1.0)))
	_paper_theme.set_stylebox("disabled", "Button", _btn_box(Color(0.80, 0.75, 0.65, 0.65), Color(0.58, 0.52, 0.42, 0.65)))
	_paper_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_paper_theme.set_color("font_color", "Button", Color(0.14, 0.12, 0.10, 1.0))
	_paper_theme.set_color("font_hover_color", "Button", Color(0.58, 0.08, 0.10, 1.0))
	_paper_theme.set_color("font_disabled_color", "Button", Color(0.52, 0.47, 0.40, 1.0))

	theme = _dark_theme


func _build_ui_layout() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.07, 1.0)
	bg.position = Vector2.ZERO
	bg.size = VIEWPORT_SIZE
	add_child(bg)

	_build_stage_panel()
	_build_bottom_bar()
	_build_parchment_ledger_panel()
	_build_outcome_banner()

	roll_tray_overlay = RollTrayOverlay.new()
	roll_tray_overlay.check_resolved.connect(_on_risk_check_resolved)
	add_child(roll_tray_overlay)


func _build_stage_panel() -> void:
	stage_panel = Panel.new()
	stage_panel.position = STAGE_RECT.position
	stage_panel.size = STAGE_RECT.size
	stage_panel.clip_contents = true
	stage_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.04, 0.05, 0.07, 1.0), Color(0.24, 0.22, 0.19, 1.0)))
	add_child(stage_panel)

	# Layer 0 & 1: Flooded Canal Architecture + Volumetric Lantern Cones
	canal_backdrop = CanalBackdrop.new()
	canal_backdrop.z_index = 0
	stage_panel.add_child(canal_backdrop)

	# Diegetic top-of-arch Turn & Exposure stamps beside hanging lantern
	top_turn_label = _make_label("[TURN 01]", Vector2(6.0, 4.0), Vector2(72.0, 12.0), Color(0.92, 0.85, 0.66), _dark_theme)
	top_turn_label.z_index = 5
	stage_panel.add_child(top_turn_label)

	top_exposure_label = _make_label("QUIET", Vector2(160.0, 4.0), Vector2(114.0, 12.0), Color(0.84, 0.78, 0.62), _dark_theme)
	top_exposure_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top_exposure_label.z_index = 5
	stage_panel.add_child(top_exposure_label)

	# Phase 6 Rival Avatar Phase Banner & Mortal Name Disruption button (shown only during Avatar fights)
	avatar_banner_label = _make_label("", Vector2(6.0, 18.0), Vector2(210.0, 12.0), Color(0.98, 0.78, 0.36), _dark_theme)
	avatar_banner_label.add_theme_font_size_override("font_size", 7)
	avatar_banner_label.z_index = 6
	avatar_banner_label.visible = false
	stage_panel.add_child(avatar_banner_label)

	naming_btn = _make_button("[ NAME! ]", Vector2(220.0, 16.0), Vector2(54.0, 14.0), _dark_theme)
	naming_btn.z_index = 6
	naming_btn.visible = false
	naming_btn.pressed.connect(func() -> void: open_mortal_name_disruption_check())
	stage_panel.add_child(naming_btn)

	_stage_tokens_root = Control.new()
	_stage_tokens_root.position = Vector2.ZERO
	_stage_tokens_root.size = STAGE_RECT.size
	_stage_tokens_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_panel.add_child(_stage_tokens_root)

	# Layer 4: Foreground Reticles, Acoustic Ripples, Glance Arrow & Delay Tick
	gaze_overlay = GazeOverlay.new()
	gaze_overlay.z_index = 4
	stage_panel.add_child(gaze_overlay)


func _rebuild_stage_tokens_from_state() -> void:
	if _stage_tokens_root == null or engine == null:
		return
	for child in _stage_tokens_root.get_children():
		child.queue_free()
	unit_widgets.clear()
	active_arena_positions.clear()

	var st := engine.state
	var token_defs: Array[Dictionary] = []

	# Position enemies cleanly: center Avatar Boss if present, else standard 3-slot spread
	var enemy_slots_3: Array[Vector2] = [Vector2(58.0, 98.0), Vector2(140.0, 92.0), Vector2(222.0, 98.0)]
	var boss_slots: Array[Vector2] = [Vector2(140.0, 90.0), Vector2(54.0, 102.0), Vector2(226.0, 102.0)]
	var has_avatar := not active_avatar_id.is_empty()

	for i in range(st.enemy_order.size()):
		var eid := st.enemy_order[i]
		var eu := st.get_unit(eid)
		if eu == null:
			continue
		var pos: Vector2
		if ARENA_POSITIONS.has(eid):
			pos = ARENA_POSITIONS[eid]
		elif has_avatar:
			pos = boss_slots[i % boss_slots.size()]
		else:
			pos = enemy_slots_3[i % enemy_slots_3.size()]
		active_arena_positions[eid] = pos

		var kind := "SLIP"
		var box := Vector2(48.0, 56.0)
		if eu.archetype == CombatUnit.ARCHETYPE_AVATAR:
			kind = "AVATAR"
			box = Vector2(64.0, 66.0)
		elif eu.archetype == CombatUnit.ARCHETYPE_SOUND_SENSITIVE:
			kind = "BELL"
		elif eu.archetype == CombatUnit.ARCHETYPE_TRUST_PREDATOR:
			kind = "STUB"
		token_defs.append({"id": eid, "z": 2, "kind": kind, "box": box, "pos": pos})

	# Position party members cleanly: Protagonist centered, companions flanking left & right
	var protag_pos := Vector2(140.0, 184.0)
	var flank_positions: Array[Vector2] = [Vector2(54.0, 182.0), Vector2(226.0, 182.0)]
	var flank_idx := 0
	for uid in st.party_order:
		var pu := st.get_unit(uid)
		if pu == null:
			continue
		var pos: Vector2
		if ARENA_POSITIONS.has(uid):
			pos = ARENA_POSITIONS[uid]
		elif pu.is_protagonist:
			pos = protag_pos
		else:
			pos = flank_positions[flank_idx % flank_positions.size()]
			flank_idx += 1
		active_arena_positions[uid] = pos
		var box := Vector2(52.0, 48.0) if pu.is_protagonist else Vector2(48.0, 46.0)
		token_defs.append({"id": uid, "z": 3, "kind": "PARTY", "box": box, "pos": pos})

	active_arena_positions["LANE_REAR"] = Vector2(140.0, 226.0)
	token_defs.append({"id": "LANE_REAR", "z": 3, "kind": "LANE", "box": Vector2(74.0, 16.0), "pos": Vector2(140.0, 226.0)})

	for td in token_defs:
		var uid := String(td["id"])
		var kind := String(td["kind"])
		var box_sz: Vector2 = td["box"]
		var center: Vector2 = td["pos"]

		var root := Control.new()
		root.position = center - box_sz * 0.5
		root.size = box_sz
		root.z_index = int(td["z"])
		_stage_tokens_root.add_child(root)

		var sprite: AnimatedSprite2D = null
		var shader_mat: ShaderMaterial = null
		if kind == "AVATAR" and avatar_frames != null:
			sprite = AnimatedSprite2D.new()
			sprite.sprite_frames = avatar_frames
			sprite.position = box_sz * 0.5
			sprite.scale = Vector2(1.25, 1.25)
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			var anim_name := uid.to_lower()
			var eu := st.get_unit(uid)
			if eu != null and eu.profile_data.has("sprite_anim"):
				anim_name = String(eu.profile_data["sprite_anim"])
			sprite.play(anim_name)
			if defocus_shader != null:
				shader_mat = ShaderMaterial.new()
				shader_mat.shader = defocus_shader
				shader_mat.set_shader_parameter("focus_amount", 1.0)
				shader_mat.set_shader_parameter("preview_blur", 0.0)
				sprite.material = shader_mat
			root.add_child(sprite)
		elif kind == "STUB" and stub_frames != null:
			sprite = AnimatedSprite2D.new()
			sprite.sprite_frames = stub_frames
			sprite.position = box_sz * 0.5
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sprite.play("idle")
			root.add_child(sprite)
		elif kind == "SLIP" and slip_frames != null:
			sprite = AnimatedSprite2D.new()
			sprite.sprite_frames = slip_frames
			sprite.position = box_sz * 0.5
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sprite.play("idle")
			if defocus_shader != null:
				shader_mat = ShaderMaterial.new()
				shader_mat.shader = defocus_shader
				shader_mat.set_shader_parameter("focus_amount", 1.0)
				shader_mat.set_shader_parameter("preview_blur", 0.0)
				sprite.material = shader_mat
			root.add_child(sprite)
		elif kind == "BELL" and bell_frames != null:
			sprite = AnimatedSprite2D.new()
			sprite.sprite_frames = bell_frames
			sprite.position = box_sz * 0.5
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sprite.play("idle")
			root.add_child(sprite)
		elif kind == "PARTY" and party_frames != null:
			sprite = AnimatedSprite2D.new()
			sprite.sprite_frames = party_frames
			sprite.position = box_sz * 0.5
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			if uid == st.protagonist_id:
				sprite.scale = Vector2(1.08, 1.08)
			sprite.play("watch_center")
			root.add_child(sprite)

		var btn := Button.new()
		btn.flat = true
		btn.position = Vector2.ZERO
		btn.size = box_sz
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_arena_token_pressed.bind(uid))
		root.add_child(btn)

		var name_y := box_sz.y - 6.0 if kind != "LANE" else 2.0
		var name_lbl := _make_label(_short_label(uid), Vector2(-12.0, name_y), Vector2(box_sz.x + 24.0, 10.0), Color(0.92, 0.90, 0.84), _dark_theme)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		root.add_child(name_lbl)

		var status_lbl := _make_label("", Vector2(-16.0, -9.0), Vector2(box_sz.x + 32.0, 10.0), Color(0.95, 0.80, 0.40), _dark_theme)
		status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		root.add_child(status_lbl)

		unit_widgets[uid] = {
			"root": root,
			"kind": kind,
			"sprite": sprite,
			"shader_mat": shader_mat,
			"button": btn,
			"name_label": name_lbl,
			"status_label": status_lbl,
		}


func open_mortal_name_disruption_check() -> Dictionary:
	if engine == null or active_avatar_id.is_empty():
		return {"ok": false}
	var av_ai := engine.get_avatar_ai(active_avatar_id)
	var av_unit := engine.state.get_unit(active_avatar_id)
	if av_ai == null or av_unit == null or not av_unit.is_alive:
		return {"ok": false}
	if not engine.state.knows_mortal_name(av_unit.template_id):
		last_turn_summary = "Mortal True Name unknown for %s." % av_unit.get_street_name()
		_refresh_all()
		return {"ok": false}
	_pending_naming_avatar_id = active_avatar_id
	var req := engine.build_risk_check_request(
		"NAMING_DISRUPTION_%s" % av_unit.template_id,
		engine.state.protagonist_id,
		D20Resolver.TRIGGER_NAMING_DISRUPTION,
		av_ai.disruption_dc,
		["FOCUS", "OPSEC_LIE"] as Array[String],
		{},
		[
			D20Resolver.make_push_option("SHOUT_UNMUTED", 3, "ROOM_EXPOSURE", 1, false),
			D20Resolver.make_push_option("ALLY_WITNESS", 2, "DROP_REAR_GAZE", 1, false),
		] as Array[Dictionary],
		"ROOM_EXPOSURE",
		1
	)
	roll_tray_overlay.open_check(req, engine.d20_resolver, engine.event_logger)
	return {"ok": true, "request": req}


func trigger_mortal_name_disruption(forced_roll: int = -1) -> Dictionary:
	if engine == null or active_avatar_id.is_empty():
		return {"ok": false}
	var res := engine.attempt_mortal_name_disruption(active_avatar_id, forced_roll)
	if bool(res.get("ok", false)):
		var dis: Dictionary = res.get("disruption", {})
		var av_prof := DataLoader.get_rival_avatar(active_avatar_id)
		var m_name := String(av_prof.get("mortal_true_name", ""))
		if bool(dis.get("succeeded", false)):
			last_turn_summary = "NAMED '%s'! %s" % [m_name, String(dis.get("disruption_type", "DISRUPTED"))]
		else:
			last_turn_summary = "Naming '%s' failed! Phase holds." % m_name
	_refresh_all()
	return res


func _build_parchment_ledger_panel() -> void:
	ledger_panel = Control.new()
	ledger_panel.position = LEDGER_RECT.position
	ledger_panel.size = LEDGER_RECT.size
	ledger_panel.clip_contents = true
	ledger_panel.theme = _paper_theme
	add_child(ledger_panel)

	# Drawn parchment paper, tack, rulings, red underlines, wax seals, tear-off stubs
	card_decor = CodebookCardDecor.new()
	ledger_panel.add_child(card_decor)

	var title_lbl := _make_label("6-SLOT CODEBOOK", Vector2(10.0, 12.0), Vector2(104.0, 11.0), INK_COLOR_BLACK, _paper_theme)
	ledger_panel.add_child(title_lbl)

	top_deck_label = _make_label("Bench-Mark Cant", Vector2(10.0, 22.0), Vector2(106.0, 10.0), Color(0.38, 0.30, 0.22, 1.0), _paper_theme)
	top_deck_label.clip_text = true
	ledger_panel.add_child(top_deck_label)

	ally_selector_btn = _make_button("CMD: COMP_A", Vector2(118.0, 16.0), Vector2(72.0, 14.0), _paper_theme)
	ally_selector_btn.pressed.connect(_on_cycle_selected_ally)
	ledger_panel.add_child(ally_selector_btn)

	# Slots 1..4 on ruled parchment lines (y = 37..189, 38px per slot)
	var roman := ["I", "II", "III", "IV"]
	var row_y := 37.0
	for i in range(CodebookLedger.TACTICAL_SLOTS.size()):
		var slot_id := CodebookLedger.TACTICAL_SLOTS[i]

		var title_s := _make_label("%s.%s" % [roman[i], slot_id], Vector2(10.0, row_y + 1.0), Vector2(40.0, 11.0), INK_COLOR_BLACK, _paper_theme)
		ledger_panel.add_child(title_s)

		var slang_lbl := _make_label("", Vector2(50.0, row_y + 1.0), Vector2(68.0, 11.0), Color(0.24, 0.20, 0.16, 1.0), _paper_theme)
		slang_lbl.clip_text = true
		ledger_panel.add_child(slang_lbl)

		var shout_btn := _make_button("SHOUT", Vector2(120.0, row_y + 1.0), Vector2(36.0, 13.0), _paper_theme)
		shout_btn.mouse_entered.connect(_on_slot_hover.bind(CommandChannel.CODED_CALLOUT, slot_id))
		shout_btn.mouse_exited.connect(clear_hover_command)
		shout_btn.pressed.connect(_on_slot_action_pressed.bind(CommandChannel.CODED_CALLOUT, slot_id))
		ledger_panel.add_child(shout_btn)

		var sign_btn := _make_button("SIGN", Vector2(158.0, row_y + 1.0), Vector2(32.0, 13.0), _paper_theme)
		sign_btn.mouse_entered.connect(_on_slot_hover.bind(CommandChannel.HAND_SIGNAL, slot_id))
		sign_btn.mouse_exited.connect(clear_hover_command)
		sign_btn.pressed.connect(_on_slot_action_pressed.bind(CommandChannel.HAND_SIGNAL, slot_id))
		ledger_panel.add_child(sign_btn)

		var ink_lbl := _make_label("S:BLK V:BLK", Vector2(10.0, row_y + 19.0), Vector2(72.0, 11.0), INK_COLOR_BLACK, _paper_theme)
		ledger_panel.add_child(ink_lbl)

		var fog_lbl := _make_label("", Vector2(82.0, row_y + 19.0), Vector2(54.0, 11.0), INK_COLOR_FOG, _paper_theme)
		ledger_panel.add_child(fog_lbl)

		var width_btn := _make_button("TIGHT", Vector2(142.0, row_y + 18.0), Vector2(48.0, 13.0), _paper_theme)
		width_btn.pressed.connect(_on_width_toggled.bind(slot_id))
		ledger_panel.add_child(width_btn)

		slot_widgets[slot_id] = {
			"y_top": row_y,
			"title_label": title_s,
			"slang_label": slang_lbl,
			"shout_btn": shout_btn,
			"sign_btn": sign_btn,
			"ink_label": ink_lbl,
			"fog_label": fog_lbl,
			"width_btn": width_btn,
		}
		row_y += 38.0

	# Slot 5: Bluff Key (next to purple wax seal at y = 192..230)
	ledger_panel.add_child(_make_label("V. BLUFF KEY", Vector2(34.0, 193.0), Vector2(76.0, 11.0), Color(0.32, 0.16, 0.44, 1.0), _paper_theme))

	bluff_key_btn = _make_button("INVERT SIGN", Vector2(34.0, 208.0), Vector2(74.0, 15.0), _paper_theme)
	bluff_key_btn.mouse_entered.connect(_on_bluff_key_hover)
	bluff_key_btn.mouse_exited.connect(clear_hover_command)
	bluff_key_btn.pressed.connect(_on_bluff_key_pressed)
	ledger_panel.add_child(bluff_key_btn)

	bluff_shout_btn = _make_button("UNARMED", Vector2(112.0, 208.0), Vector2(78.0, 15.0), _paper_theme)
	bluff_shout_btn.mouse_entered.connect(_on_bluff_shout_hover)
	bluff_shout_btn.mouse_exited.connect(clear_hover_command)
	bluff_shout_btn.pressed.connect(_on_bluff_shout_pressed)
	ledger_panel.add_child(bluff_shout_btn)

	# Slot 6: Tear-off Passphrase Stub Labels (y = 240..260)
	pass_stub_labels.clear()
	var stub_w := (LEDGER_RECT.size.x - 12.0) / 3.0
	var stub_roman := ["PASS I", "PASS II", "PASS III"]
	for i in range(3):
		var sx := 6.0 + float(i) * stub_w
		var pl := _make_label(stub_roman[i], Vector2(sx + 2.0, 244.0), Vector2(stub_w - 4.0, 12.0), INK_COLOR_BLACK, _paper_theme)
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ledger_panel.add_child(pl)
		pass_stub_labels.append(pl)


func _build_bottom_bar() -> void:
	bottom_bar = Panel.new()
	bottom_bar.position = BOTTOM_RECT.position
	bottom_bar.size = BOTTOM_RECT.size
	bottom_bar.add_theme_stylebox_override("panel", _flat_box(Color(0.08, 0.08, 0.10, 1.0), Color(0.28, 0.25, 0.20, 1.0)))
	add_child(bottom_bar)

	protag_action_btn = _make_button("PROTAG: HOLD", Vector2(4.0, 3.0), Vector2(68.0, 13.0), _dark_theme)
	protag_action_btn.pressed.connect(_on_toggle_protag_action)
	bottom_bar.add_child(protag_action_btn)

	silence_btn = _make_button("SILENCE", Vector2(74.0, 3.0), Vector2(44.0, 13.0), _dark_theme)
	silence_btn.pressed.connect(_on_total_silence_pressed)
	bottom_bar.add_child(silence_btn)

	gamble_btn = _make_button("d20 RISK", Vector2(120.0, 3.0), Vector2(48.0, 13.0), _dark_theme)
	gamble_btn.pressed.connect(_on_gamble_risk_pressed)
	bottom_bar.add_child(gamble_btn)

	reset_btn = _make_button("RST", Vector2(170.0, 3.0), Vector2(28.0, 13.0), _dark_theme)
	reset_btn.pressed.connect(func() -> void: setup_vertical_slice_encounter({"demo_fog_tool_for_comp_b": true}))
	bottom_bar.add_child(reset_btn)

	flee_btn = _make_button("FLEE", Vector2(170.0, 3.0), Vector2(28.0, 13.0), _dark_theme)
	flee_btn.visible = false
	flee_btn.pressed.connect(func() -> void: trigger_tactical_retreat())
	bottom_bar.add_child(flee_btn)

	# Diegetic companion tells (no numeric Sanity/Nerve/Doubt bars!)
	companion_tells_label = _make_label("", Vector2(200.0, 4.0), Vector2(76.0, 12.0), Color(0.84, 0.78, 0.66), _dark_theme)
	companion_tells_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	companion_tells_label.clip_text = true
	bottom_bar.add_child(companion_tells_label)

	hover_status_label = _make_label("", Vector2(4.0, 19.0), Vector2(272.0, 12.0), Color(0.98, 0.84, 0.38), _dark_theme)
	hover_status_label.clip_text = true
	bottom_bar.add_child(hover_status_label)

	log_line_label = hover_status_label


func _build_outcome_banner() -> void:
	outcome_panel = Panel.new()
	outcome_panel.position = Vector2(24.0, 62.0)
	outcome_panel.size = Vector2(232.0, 108.0)
	outcome_panel.z_index = 20
	outcome_panel.visible = false
	outcome_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.08, 0.07, 0.08, 0.96), Color(0.90, 0.74, 0.36, 1.0)))
	add_child(outcome_panel)

	outcome_title_label = _make_label("ROOM CLEARED", Vector2(8.0, 8.0), Vector2(216.0, 14.0), Color(0.98, 0.86, 0.44), _dark_theme)
	outcome_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outcome_panel.add_child(outcome_title_label)

	outcome_body_label = _make_label("", Vector2(10.0, 26.0), Vector2(212.0, 50.0), Color(0.86, 0.82, 0.74), _dark_theme)
	outcome_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outcome_body_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outcome_body_label.add_theme_font_size_override("font_size", 7)
	outcome_panel.add_child(outcome_body_label)

	outcome_btn_primary = _make_button("[ CONTINUE ]", Vector2(12.0, 82.0), Vector2(100.0, 18.0), _dark_theme)
	outcome_btn_primary.pressed.connect(_on_outcome_primary_pressed)
	outcome_panel.add_child(outcome_btn_primary)

	outcome_btn_secondary = _make_button("[ SHATTER ]", Vector2(120.0, 82.0), Vector2(100.0, 18.0), _dark_theme)
	outcome_btn_secondary.pressed.connect(_on_outcome_secondary_pressed)
	outcome_panel.add_child(outcome_btn_secondary)


func _show_outcome_panel(outcome_type: String) -> void:
	if outcome_panel == null or engine == null:
		return
	var st := engine.state
	var is_boss := bool(live_encounter_meta.get("is_boss", false)) or not active_avatar_id.is_empty()
	outcome_panel.visible = true

	if outcome_type == EncounterBridge.OUTCOME_VICTORY:
		outcome_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.08, 0.08, 0.09, 0.96), Color(0.90, 0.74, 0.36, 1.0)))
		var alive_cnt := st.get_living_party().size()
		if is_boss:
			var av_prof := DataLoader.get_rival_avatar(active_avatar_id)
			var anchor_name := String(av_prof.get("ritual_anchor_id", "ANCHOR")).replace("_", " ")
			outcome_title_label.text = "AVATAR TOPPLED"
			outcome_title_label.modulate = Color(0.98, 0.86, 0.44)
			outcome_body_label.text = "%s broken (%d/%d standing).\nClaim %s for Ascension Weight, or Shatter it toward the Quiet Abort?" % [
				String(av_prof.get("liturgy_title", active_avatar_id)),
				alive_cnt,
				st.party_order.size(),
				anchor_name,
			]
			outcome_btn_primary.text = "[ CLAIM ANCHOR ]"
			outcome_btn_primary.position = Vector2(12.0, 82.0)
			outcome_btn_primary.set_deferred("size", Vector2(100.0, 18.0))
			outcome_btn_secondary.visible = true
			outcome_btn_secondary.text = "[ SHATTER ANCHOR ]"
			outcome_btn_secondary.position = Vector2(120.0, 82.0)
			outcome_btn_secondary.set_deferred("size", Vector2(100.0, 18.0))
		else:
			outcome_title_label.text = "ROOM CLEARED"
			outcome_title_label.modulate = Color(0.96, 0.86, 0.46)
			outcome_body_label.text = "Threats neutralized in %s.\nSquad standing: %d/%d | Exposure: %d\nCodebook ink & finite salvage preserved." % [
				st.room_id,
				alive_cnt,
				st.party_order.size(),
				st.room_exposure,
			]
			outcome_btn_primary.text = "[ CONTINUE ]" if live_encounter_mode else "[ RESET ARENA ]"
			outcome_btn_primary.position = Vector2(56.0, 82.0)
			outcome_btn_primary.set_deferred("size", Vector2(120.0, 18.0))
			outcome_btn_secondary.visible = false
	else:
		outcome_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.11, 0.05, 0.06, 0.97), Color(0.86, 0.24, 0.24, 1.0)))
		outcome_title_label.text = "THE LAMPS GO OUT"
		outcome_title_label.modulate = Color(0.98, 0.34, 0.32)
		outcome_body_label.text = "The squad fell in %s.\nNo witness remains to keep the lantern lit." % st.room_id
		outcome_btn_primary.text = "[ RELOAD SAVE ]" if live_encounter_mode else "[ RESET ARENA ]"
		outcome_btn_primary.position = Vector2(12.0, 82.0)
		outcome_btn_primary.set_deferred("size", Vector2(100.0, 18.0))
		outcome_btn_secondary.visible = live_encounter_mode
		outcome_btn_secondary.text = "[ RETURN TITLE ]"
		outcome_btn_secondary.position = Vector2(120.0, 82.0)
		outcome_btn_secondary.set_deferred("size", Vector2(100.0, 18.0))


func _on_outcome_primary_pressed() -> void:
	if not live_encounter_mode:
		setup_vertical_slice_encounter({"demo_fog_tool_for_comp_b": true})
		return
	if _pending_outcome_type == EncounterBridge.OUTCOME_VICTORY:
		confirm_encounter_outcome(false, "")
	else:
		confirm_encounter_outcome(false, "RELOAD_SAVE")


func _on_outcome_secondary_pressed() -> void:
	if not live_encounter_mode:
		setup_vertical_slice_encounter({"demo_fog_tool_for_comp_b": true})
		return
	if _pending_outcome_type == EncounterBridge.OUTCOME_VICTORY:
		confirm_encounter_outcome(true, "")
	else:
		confirm_encounter_outcome(false, "TITLE")


func _refresh_all() -> void:
	if engine == null:
		return
	var st := engine.state

	if reset_btn != null:
		reset_btn.visible = not live_encounter_mode
	if flee_btn != null:
		flee_btn.visible = live_encounter_mode
		flee_btn.disabled = _encounter_resolved or not _pending_outcome_type.is_empty()

	top_turn_label.text = "[TURN %02d]" % st.turn
	top_exposure_label.text = "LAMP: QUIET" if st.room_exposure == 0 else "LAMP: ALERT (%d)" % st.room_exposure
	top_deck_label.text = st.codebook.active_deck_display_name

	# Update Phase 6 Rival Avatar Phase Banner & [ NAME! ] Disruption button
	if not active_avatar_id.is_empty() and engine.get_avatar_ai(active_avatar_id) != null:
		var av_unit := st.get_unit(active_avatar_id)
		var av_ai := engine.get_avatar_ai(active_avatar_id)
		if av_unit != null and av_unit.is_alive:
			avatar_banner_label.visible = true
			avatar_banner_label.text = "%s // %s" % [
				av_unit.get_display_name().to_upper(),
				av_ai.get_phase_badge(st.turn),
			]
			naming_btn.visible = true
			var known := st.knows_mortal_name(av_unit.template_id)
			naming_btn.disabled = not known
			naming_btn.text = "[ NAME! ]" if known else "[ ?NAME ]"
		else:
			avatar_banner_label.visible = true
			avatar_banner_label.text = "AVATAR TOPPLED — ANCHOR EXPOSED"
			naming_btn.visible = false
	else:
		avatar_banner_label.visible = false
		naming_btn.visible = false

	# Update Parchment Codebook slots & decorative wax seals / underlines
	ally_selector_btn.text = "CMD: %s" % _short_label(selected_ally_id)
	var decor_slots: Array[Dictionary] = []
	for slot_id in CodebookLedger.TACTICAL_SLOTS:
		var slot_data := st.codebook.get_slot(slot_id)
		var sw: Dictionary = slot_widgets[slot_id]
		var slang_lbl: Label = sw["slang_label"]
		var ink_lbl: Label = sw["ink_label"]
		var fog_lbl: Label = sw["fog_label"]
		var width_btn: Button = sw["width_btn"]

		slang_lbl.text = String(slot_data.get("shout_text", slot_id))
		var s_ink := String(slot_data.get("shout_ink", CodebookLedger.INK_BLACK))
		var v_ink := String(slot_data.get("sign_ink", CodebookLedger.INK_BLACK))
		ink_lbl.text = "S:%s V:%s" % [_ink_stamp(s_ink), _ink_stamp(v_ink)]
		ink_lbl.modulate = _ink_color(s_ink)

		var fog_units: Array = slot_data.get("fog_unit_ids", [])
		if fog_units.is_empty():
			fog_lbl.text = ""
		else:
			var pins: PackedStringArray = []
			for fu in fog_units:
				pins.append("[%s]" % _short_pin(String(fu)))
			fog_lbl.text = "FOG:" + "".join(pins)

		width_btn.text = String(slot_data.get("sign_width", CodebookLedger.WIDTH_TIGHT))
		decor_slots.append({
			"y_top": float(sw["y_top"]),
			"shout_ink": s_ink,
			"sign_ink": v_ink,
			"has_fog": not fog_units.is_empty(),
		})

	var bluff_armed := st.has_invert_bluff(selected_ally_id)
	bluff_shout_btn.disabled = not bluff_armed
	bluff_shout_btn.text = "BLUFF:HOLD" if bluff_armed else "UNARMED"

	var pass_used: Array[bool] = []
	for i in range(pass_stub_labels.size()):
		var is_used := true
		if i < st.codebook.passphrase_strip.size():
			is_used = bool(st.codebook.passphrase_strip[i].get("used", false))
		pass_used.append(is_used)
		pass_stub_labels[i].visible = not is_used

	card_decor.update_card(decor_slots, bluff_armed, pass_used)

	protag_action_btn.text = "%s: %s" % [_short_label(st.protagonist_id), protagonist_action_slot]
	companion_tells_label.text = _build_diegetic_companion_tells()

	_refresh_stage_visuals(_compute_current_preview())


func _refresh_stage_visuals(preview: Dictionary) -> void:
	if engine == null:
		return
	var st := engine.state
	var risk_targets: Array = preview.get("unwatched_risk_targets", [])
	var hover_ally := String(preview.get("target_ally_id", ""))
	var hover_breaks_gaze := bool(preview.get("will_break_gaze", false)) or bool(preview.get("will_trigger_glance_arrow", false))

	var watched_sight_ids: Array[String] = []
	var unwatched_ids: Array[String] = []
	var listener_states: Dictionary = {}

	# Update unit sprites, Optical Focus/Defocus shader uniforms, and head-turn poses!
	for uid_var in unit_widgets.keys():
		var uid := String(uid_var)
		var w: Dictionary = unit_widgets[uid]
		var name_lbl: Label = w["name_label"]
		var status_lbl: Label = w["status_label"]
		var sprite: AnimatedSprite2D = w["sprite"]
		var shader_mat: ShaderMaterial = w["shader_mat"]

		if uid == "LANE_REAR":
			name_lbl.text = "LOOK REAR"
			status_lbl.text = ""
			continue

		var u := st.get_unit(uid)
		if u == null:
			continue

		var marker := "*" if uid == selected_watcher_id else ""
		if uid == selected_ally_id:
			marker = ">"
		elif uid == selected_enemy_target_id:
			marker = "+"
		name_lbl.text = "%s%s" % [marker, _short_label(uid)]

		if u.team == CombatUnit.TEAM_ENEMY:
			if not u.is_alive:
				status_lbl.text = "DOWN"
				status_lbl.modulate = Color(0.5, 0.5, 0.5)
				if sprite != null:
					sprite.modulate = Color(0.35, 0.35, 0.35, 0.5)
				continue

			if u.archetype == CombatUnit.ARCHETYPE_AVATAR:
				var av_ai := engine.get_avatar_ai(u.unit_id)
				var gaze_cnt := st.gaze_graph.get_gaze_count(u.unit_id, st.units)
				var acts_stalker := av_ai != null and av_ai.is_acting_as_stalker()
				var is_watched := (not acts_stalker) or gaze_cnt >= 1
				if acts_stalker and gaze_cnt == 0:
					unwatched_ids.append(u.unit_id)
				elif gaze_cnt >= 1:
					watched_sight_ids.append(u.unit_id)
				if av_ai != null and av_ai.is_acting_as_listener():
					listener_states[u.unit_id] = av_ai.embedded_listener.state if av_ai.embedded_listener != null else "LISTENING"
				status_lbl.text = "HP:%d/%d" % [u.hp, u.max_hp]
				status_lbl.modulate = Color(0.98, 0.84, 0.44) if is_watched else Color(0.98, 0.28, 0.28)
				if shader_mat != null:
					shader_mat.set_shader_parameter("focus_amount", 1.0 if is_watched else 0.0)
					shader_mat.set_shader_parameter("preview_blur", 1.0 if risk_targets.has(u.unit_id) else 0.0)
			elif u.archetype == CombatUnit.ARCHETYPE_SIGHT_SENSITIVE:
				var gaze_cnt := st.gaze_graph.get_gaze_count(u.unit_id, st.units)
				var is_watched := gaze_cnt >= 1 or st.flare_pinned_turns > 0
				var will_lose_focus := risk_targets.has(u.unit_id)
				if is_watched:
					watched_sight_ids.append(u.unit_id)
					status_lbl.text = "HP:%d FOCUS" % u.hp
					status_lbl.modulate = Color(0.94, 0.84, 0.54) if not will_lose_focus else Color(0.98, 0.60, 0.22)
				else:
					unwatched_ids.append(u.unit_id)
					status_lbl.text = "UNWATCHED!"
					status_lbl.modulate = Color(0.98, 0.26, 0.28)
				if sprite != null:
					sprite.play("idle" if is_watched else "alert")
					sprite.modulate = Color(1.0, 0.96, 0.88, 1.0) if is_watched else Color(0.90, 0.72, 0.74, 1.0)
				if shader_mat != null:
					shader_mat.set_shader_parameter("focus_amount", 1.0 if is_watched else 0.0)
					shader_mat.set_shader_parameter("preview_blur", 1.0 if will_lose_focus else 0.0)
			elif u.archetype == CombatUnit.ARCHETYPE_TRUST_PREDATOR:
				var samples := st.get_mimic_voice_samples(st.protagonist_id)
				status_lbl.text = "HP:%d SMP:%d" % [u.hp, samples]
				status_lbl.modulate = Color(0.84, 0.62, 0.94)
			else:
				var b_ai := engine.get_bell_ear_ai(u.unit_id)
				var b_state := b_ai.state if b_ai != null else "LISTENING"
				listener_states[u.unit_id] = b_state
				status_lbl.text = "HP:%d %s" % [u.hp, b_state.left(5)]
				status_lbl.modulate = Color(0.94, 0.74, 0.38)
				if sprite != null:
					sprite.play("clocking" if b_state != BellEarAI.STATE_LISTENING else "idle")
		else:
			status_lbl.text = "HP:%d" % u.hp
			status_lbl.modulate = Color(0.96, 0.88, 0.62) if u.is_protagonist else Color(0.76, 0.88, 0.66)
			if sprite != null:
				if u.is_protagonist:
					sprite.modulate = Color(0.96, 0.92, 0.86)
				elif st.party_order.find(uid) == 1:
					sprite.modulate = Color(0.84, 0.90, 0.82)
				else:
					sprite.modulate = Color(0.86, 0.84, 0.94)
				var pose := _resolve_party_head_pose(uid, st.gaze_graph.get_primary_target(uid), hover_ally, hover_breaks_gaze)
				sprite.play(pose)

	# Build gaze link descriptors
	var links: Array[Dictionary] = []
	for uid in st.party_order:
		var u := st.get_unit(uid)
		if u == null or not u.is_alive:
			continue
		for target_id in st.gaze_graph.get_targets_of(uid):
			links.append({
				"from_id": uid,
				"to_id": target_id,
				"is_protagonist": u.is_protagonist,
			})

	var lantern_offsets := {}
	var eye_offsets := {}
	var l_off := Vector2(11.0, -6.0)
	var e_off := Vector2(0.0, -10.0)
	if party_sheet != null and party_sheet.is_loaded:
		var lp := party_sheet.get_slice_anchor("lantern_origin", 0)
		l_off = Vector2(lp.x - 16.0, lp.y - 18.0)
		var ep := party_sheet.get_slice_anchor("eye_origin", 0)
		e_off = Vector2(ep.x - 16.0, ep.y - 18.0)

	for uid in st.units.keys():
		lantern_offsets[String(uid)] = l_off
		eye_offsets[String(uid)] = e_off if st.get_unit(String(uid)).team == CombatUnit.TEAM_PARTY else Vector2(0.0, -4.0)

	canal_backdrop.update_stage(
		active_arena_positions,
		lantern_offsets,
		links,
		preview,
		st.room_exposure,
		st.lantern_lit
	)
	gaze_overlay.update_overlay(
		active_arena_positions,
		eye_offsets,
		links,
		unwatched_ids,
		selected_watcher_id,
		preview,
		watched_sight_ids,
		listener_states
	)

	# Bottom bar readout: shows deterministic hover preview when hovering, else last turn summary
	if preview.is_empty():
		hover_status_label.text = last_turn_summary
		hover_status_label.modulate = Color(0.80, 0.82, 0.86)
		return

	hover_status_label.modulate = Color(0.98, 0.86, 0.40)
	var parts: PackedStringArray = []
	if bool(preview.get("will_trigger_glance_arrow", false)):
		parts.append("GLANCE ARROW (drops Gaze)")
	if bool(preview.get("will_trigger_delay_tick", false)):
		parts.append("DELAY TICK (E.O.R., keeps Gaze)")
	if bool(preview.get("will_trigger_listener_interrupt", false)):
		parts.append("!BELL-EAR INTERRUPT!")
	if bool(preview.get("will_bait_listener", false)):
		parts.append("BLUFF BAITS BELL-EAR -> INVERT")
	if bool(preview.get("will_miss_tunnel_vision", false)):
		parts.append("MISS: TUNNEL VISION (use BROAD)")
	if not risk_targets.is_empty():
		parts.append("DEFOCUS: %s" % ",".join(PackedStringArray(risk_targets)))
	if parts.is_empty():
		if bool(preview.get("will_break_gaze", false)):
			parts.append("Turns Gaze -> Protagonist")
		else:
			parts.append("CLEAN COMMAND (focus intact)")
	hover_status_label.text = " | ".join(parts)


func _resolve_party_head_pose(
	uid: String,
	gaze_target: String,
	hover_ally: String,
	hover_breaks_gaze: bool
) -> String:
	if uid == hover_ally and hover_breaks_gaze:
		return "glance_protag"
	var protag_id := engine.state.protagonist_id if engine != null else "PROTAGONIST"
	if gaze_target == protag_id or gaze_target == "LANE_REAR":
		return "glance_protag"
	if not active_arena_positions.has(uid) or not active_arena_positions.has(gaze_target):
		return "watch_center"
	var dx := (active_arena_positions[gaze_target] as Vector2).x - (active_arena_positions[uid] as Vector2).x
	if dx < -28.0:
		return "watch_left"
	if dx > 28.0:
		return "watch_right"
	return "watch_center"


func _on_arena_token_pressed(token_id: String) -> void:
	if engine == null:
		return
	var u := engine.state.get_unit(token_id)
	if u != null and u.team == CombatUnit.TEAM_PARTY:
		if selected_watcher_id == token_id:
			if not u.is_protagonist:
				selected_ally_id = token_id
		elif token_id == engine.state.protagonist_id and selected_watcher_id != token_id:
			assign_gaze_lock(selected_watcher_id, token_id)
		else:
			selected_watcher_id = token_id
			if not u.is_protagonist:
				selected_ally_id = token_id
			last_turn_summary = "Watcher: %s. Click enemy to focus lantern." % _short_label(token_id)
		_refresh_all()
		return

	if u != null and u.team == CombatUnit.TEAM_ENEMY:
		selected_enemy_target_id = token_id
	assign_gaze_lock(selected_watcher_id, token_id)


func _on_cycle_selected_ally() -> void:
	if engine == null:
		return
	var comps := engine.state.get_living_companions()
	if comps.is_empty():
		return
	var ids: Array[String] = []
	for c in comps:
		ids.append(c.unit_id)
	var idx := ids.find(selected_ally_id)
	selected_ally_id = ids[(idx + 1) % ids.size()]
	_refresh_all()


func _on_toggle_protag_action() -> void:
	protagonist_action_slot = "BREAK" if protagonist_action_slot == "HOLD" else "HOLD"
	_refresh_all()


func _on_width_toggled(slot_id: String) -> void:
	toggle_slot_width(slot_id)


func _on_slot_hover(channel: String, slot_id: String) -> void:
	set_hover_command(_build_slot_command(channel, slot_id))


func _on_slot_action_pressed(channel: String, slot_id: String) -> void:
	execute_command_turn(_build_slot_command(channel, slot_id))


func _on_bluff_key_hover() -> void:
	set_hover_command(CommandChannel.make_bluff_key_sign(selected_ally_id))


func _on_bluff_key_pressed() -> void:
	execute_command_turn(CommandChannel.make_bluff_key_sign(selected_ally_id))


func _on_bluff_shout_hover() -> void:
	set_hover_command(CommandChannel.make_tactical_bluff(selected_ally_id, CodebookLedger.SLOT_HOLD, selected_enemy_target_id))


func _on_bluff_shout_pressed() -> void:
	execute_command_turn(CommandChannel.make_tactical_bluff(selected_ally_id, CodebookLedger.SLOT_HOLD, selected_enemy_target_id))


func _on_total_silence_pressed() -> void:
	execute_command_turn(CommandChannel.make_total_silence())


func _on_gamble_risk_pressed() -> void:
	open_combat_risk_check()


func open_combat_risk_check(custom_request: Dictionary = {}) -> void:
	if engine == null or roll_tray_overlay == null:
		return
	var req: Dictionary = custom_request.duplicate(true)
	if req.is_empty():
		var pushes: Array[Dictionary] = [
			D20Resolver.make_push_option("STRIKE_MATCH", 3, "ROOM_EXPOSURE", 1, false),
			D20Resolver.make_push_option("ALLY_SPOT", 2, "DROP_REAR_GAZE", 1, false),
		]
		req = engine.build_risk_check_request(
			"UNSCRIPTED_BLUFF_%s" % selected_ally_id,
			engine.state.protagonist_id,
			D20Resolver.TRIGGER_COMBAT_IMPROVISATION,
			14,
			["FOCUS", "COOP"] as Array[String],
			{},
			pushes,
			"ROOM_EXPOSURE",
			1
		)
		req["title"] = "UNSCRIPTED BLUFF (%s)" % _short_label(selected_ally_id)
		# Include selected companion's psychological modifiers transparently (e.g., TUNNEL_VISION +4, HIGH_DOUBT -3).
		var ally_mods := engine.state.psychology.collect_risk_check_modifiers(selected_ally_id, ["FOCUS", "COOP"] as Array[String])
		var existing_mods: Array = req.get("modifiers", [])
		var seen: Dictionary = {}
		for em in existing_mods:
			if typeof(em) == TYPE_DICTIONARY:
				seen[String(em.get("source", ""))] = true
		for am in ally_mods:
			var src := String(am.get("source", ""))
			if not seen.has(src):
				existing_mods.append(am)
				seen[src] = true
		req["modifiers"] = existing_mods

	roll_tray_overlay.open_check(req, engine.d20_resolver, engine.event_logger)


func _on_risk_check_resolved(result: Dictionary) -> void:
	if engine == null:
		return
	var applied := engine.apply_risk_check_result(result)
	var cid := String(result.get("check_id", ""))
	var out := String(result.get("outcome", ""))
	var total := int(result.get("total", 0))
	var dc := int(result.get("target_dc", 0))

	if cid.begins_with("NAMING_DISRUPTION_") and not _pending_naming_avatar_id.is_empty():
		var av_id := _pending_naming_avatar_id
		_pending_naming_avatar_id = ""
		var av_unit := engine.state.get_unit(av_id)
		var av_ai := engine.get_avatar_ai(av_id)
		if av_unit != null and av_ai != null:
			var dis := av_ai.apply_mortal_name_disruption(av_unit, engine.state, result, engine.event_logger)
			var m_name := String(av_unit.profile_data.get("mortal_true_name", av_id))
			if bool(dis.get("succeeded", false)):
				last_turn_summary = "NAMED '%s'! %s" % [m_name, String(dis.get("disruption_type", "DISRUPTED"))]
			else:
				last_turn_summary = "NAMING '%s' FAILED (%d vs DC %d)" % [m_name, total, dc]
			_check_encounter_end()
			_refresh_all()
			return

	if cid.begins_with("UNSCRIPTED_BLUFF") and bool(result.get("succeeded", false)):
		engine.state.set_invert_bluff(selected_ally_id)

	var cost_notes: PackedStringArray = []
	if int(applied.get("room_exposure_added", 0)) > 0:
		cost_notes.append("+%d EXP" % int(applied["room_exposure_added"]))
	var dropped: Array = applied.get("dropped_gaze_units", [])
	if not dropped.is_empty():
		cost_notes.append("REAR DROPPED")
	var spiked: Array = applied.get("doubt_spiked_units", [])
	if not spiked.is_empty():
		cost_notes.append("DOUBT SPIKED")

	var suffix := "" if cost_notes.is_empty() else " | %s" % ", ".join(cost_notes)
	last_turn_summary = "d20 %s (%d vs DC %d)%s" % [out, total, dc, suffix]
	_check_encounter_end()
	_refresh_all()


func _build_slot_command(channel: String, slot_id: String) -> Dictionary:
	if channel == CommandChannel.HAND_SIGNAL:
		var width := engine.state.codebook.get_sign_width(slot_id)
		return CommandChannel.make_hand_signal(selected_ally_id, slot_id, selected_enemy_target_id, width)
	return CommandChannel.make_coded_callout(selected_ally_id, slot_id, selected_enemy_target_id)


func _build_diegetic_companion_tells() -> String:
	var tells: PackedStringArray = []
	for comp in engine.state.get_living_companions():
		var tags: PackedStringArray = []
		if engine.state.has_invert_bluff(comp.unit_id):
			tags.append("BLF")
		var psych := engine.state.psychology.get_profile(comp.unit_id)
		if psych != null:
			for t in psych.get_diegetic_tells():
				if t != "STEADY":
					tags.append(_short_tell(t))
		else:
			for ns in comp.active_nerve_states:
				tags.append(ns.left(5))
			for ds in comp.active_doubt_states:
				tags.append(ds.left(5))
		if tags.is_empty():
			tags.append("OK")
		tells.append("%s:%s" % [_short_pin(comp.unit_id), "/".join(tags)])
	return " ".join(tells)


func _short_tell(tell_code: String) -> String:
	match tell_code:
		"RIGID_STARE":
			return "RIGID"
		"SHIFTY_EYES":
			return "JUMPY"
		"MUTTERING":
			return "MUTTR"
		"CHECKS_FACE":
			return "VERIF"
		"ARMS_CROSSED":
			return "REFUS"
		"BOUND_OATH":
			return "OATH"
		_:
			return tell_code.left(5)


func _format_turn_summary(res: Dictionary) -> String:
	var t := int(res.get("turn", 1))
	var interrupts: Array = res.get("interrupts", [])
	var baited: Array = res.get("baited_reactions", [])
	var unwatched: Array = res.get("unwatched_triggers", [])
	if not interrupts.is_empty():
		return "T%d: INTERRUPT by %s!" % [t, String(interrupts[0].get("listener_id", ""))]
	if not baited.is_empty():
		return "T%d: BLUFF BAITED %s! Inverted strike landed." % [t, String(baited[0].get("listener_id", ""))]
	if not unwatched.is_empty():
		return "T%d: DEFOCUSED %s -> %s!" % [t, String(unwatched[0].get("unit_id", "")), String(unwatched[0].get("disruption", ""))]
	return "T%d: Resolved cleanly. All Slips pinned." % t


func _short_label(uid: String) -> String:
	match uid:
		"PROTAGONIST":
			return "PROTAG"
		"COMPANION_A":
			return "COMP_A"
		"COMPANION_B":
			return "COMP_B"
		"STALKER_01":
			return "SLIP_1"
		"STALKER_02":
			return "SLIP_2"
		"LISTENER_01":
			return "BELL_1"
		"THE_PARHELION":
			return "DRY-LID"
		"THE_CAST_TONGUE":
			return "COPPER"
		"THE_RED_INDENTURE":
			return "WAX-TEETH"
		"THE_OVERGRAFT":
			return "4-ELBOWS"
		_:
			if engine != null:
				var u := engine.state.get_unit(uid)
				if u != null:
					var st_name := u.get_street_name()
					if not st_name.is_empty() and st_name != uid:
						return st_name.split(" ")[0].to_upper().left(9)
			return uid.left(9)


func _short_pin(uid: String) -> String:
	if uid == "COMPANION_A":
		return "A"
	if uid == "COMPANION_B":
		return "B"
	return uid.left(1)


func _ink_stamp(ink: String) -> String:
	match ink:
		CodebookLedger.INK_BLACK:
			return "BLK"
		CodebookLedger.INK_RED_UNDERLINE:
			return "RED_"
		CodebookLedger.INK_BURNED_EAR:
			return "EAR!"
		CodebookLedger.INK_BURNED_EYE:
			return "EYE!"
		CodebookLedger.INK_PENCIL_FOG:
			return "FOG"
		_:
			return "BLK"


func _ink_color(ink: String) -> Color:
	match ink:
		CodebookLedger.INK_RED_UNDERLINE:
			return INK_COLOR_RED
		CodebookLedger.INK_BURNED_EAR, CodebookLedger.INK_BURNED_EYE:
			return INK_COLOR_BURNED
		CodebookLedger.INK_PENCIL_FOG:
			return INK_COLOR_FOG
		_:
			return INK_COLOR_BLACK


func _flat_box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	return sb


func _btn_box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.content_margin_left = 2.0
	sb.content_margin_right = 2.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	return sb


func _make_label(text_val: String, pos: Vector2, sz: Vector2, col: Color, target_theme: Theme) -> Label:
	var lbl := Label.new()
	lbl.theme = target_theme
	lbl.text = text_val
	lbl.position = pos
	lbl.size = sz
	lbl.modulate = col
	return lbl


func _make_button(text_val: String, pos: Vector2, sz: Vector2, target_theme: Theme) -> Button:
	var btn := Button.new()
	btn.theme = target_theme
	btn.clip_text = true
	btn.text = text_val
	btn.position = pos
	btn.size = sz
	btn.set_deferred("size", sz)
	return btn
