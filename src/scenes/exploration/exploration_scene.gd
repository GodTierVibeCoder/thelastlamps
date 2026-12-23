class_name ExplorationScene
extends Control
## Phase 4 480x270 Top-Down Exploration HUD & Doorway Scouting Scene (UI_WIREFRAMES.md Section 1).
## Hosts 16x16 LDtk room viewport with LightOccluder2D wall occluders, compact top Pace & Marching
## Watch strip, anti-automap Hand-Drawn Sketch card, bottom Scavenge/Trail/Scout/Shop action bar,
## centered Doorway Scouting modal, RollTrayOverlay, and SpeculatorShopOverlay.
## Hard Rule: Zero ScrollContainers and zero numeric Sanity/Nerve/Doubt progress bars.

const VIEWPORT_SIZE := Vector2(480.0, 270.0)
const DEFAULT_MAP_PATH := "res://assets/maps/zone0_dry_sluices_floor.ldtk"

var ldtk_map: LdtkMap
var engine: ExplorationEngine
var shop: SpeculatorShop
var codebook: CodebookLedger

var _dark_theme: Theme
var _paper_theme: Theme

# Top strip
var pace_btn: Button
var point_btn: Button
var rear_btn: Button
var listen_btn: Button
var salvage_label: Label
var room_label: Label

# Stage & Sketch panels
var map_container: Panel
var map_view: ExplorationMapView
var sketch_card: HandDrawnSketchCard
var gear_summary_label: Label
var sensory_feed_label: Label

# Bottom bar
var lamp_btn: Button
var probe_btn: Button
var touch_btn: Button
var mark_btn: Button
var scout_btn: Button
var sketch_btn: Button
var shop_btn: Button
var camp_btn: Button
var npc_btn: Button
var bottom_status_label: Label

# Doorway Scouting Modal (UI_WIREFRAMES.md Section 1)
var doorway_modal_scrim: ColorRect
var doorway_modal: Panel
var door_title_label: Label
var door_listen_label: Label
var door_peek_label: Label
var door_lock_gaze_btn: Button
var door_flash_sign_btn: Button
var door_breach_btn: Button
var door_back_btn: Button

var active_scout_door_id: String = ""
var pre_breach_lock_front: bool = true
var pre_breach_flash_sign: bool = false
var _pending_blind_touch_node_id: String = ""
var last_status_message: String = "WASD/Arrows to move. Press SCOUT near doors or TOUCH near crates."

# Mounted overlays & campaign state
var active_campaign: CampaignState
var camp_overlay: BlackoutCampScene
var shop_overlay: SpeculatorShopOverlay
var roll_tray_overlay: RollTrayOverlay
var npc_overlay: NpcEncounterOverlay


func _ready() -> void:
	custom_minimum_size = VIEWPORT_SIZE
	size = VIEWPORT_SIZE
	_build_themes()
	_build_layout()
	setup_floor_session()


func _unhandled_input(event: InputEvent) -> void:
	if roll_tray_overlay.visible or shop_overlay.visible or camp_overlay.visible or doorway_modal.visible or (npc_overlay != null and npc_overlay.visible):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_W, KEY_UP:
				move_party(Vector2i(0, -1))
			KEY_S, KEY_DOWN:
				move_party(Vector2i(0, 1))
			KEY_A, KEY_LEFT:
				move_party(Vector2i(-1, 0))
			KEY_D, KEY_RIGHT:
				move_party(Vector2i(1, 0))


func setup_floor_session(map_path: String = DEFAULT_MAP_PATH) -> void:
	DataLoader.ensure_loaded()
	ldtk_map = LdtkMap.new()
	ldtk_map.load_from_file(map_path)

	var exp_state := ExplorationState.new()
	exp_state.salvage_count = 3
	exp_state.add_party_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false))
	exp_state.add_item("WAXED_CHALK", 5)
	exp_state.add_item("KNOTTED_TWINE", 4)
	exp_state.add_item("IRON_FORGERY_PINS", 2)
	exp_state.add_item("BRASS_PLUMB_MIRROR", -1)

	EventLog.clear()
	engine = ExplorationEngine.new(ldtk_map, exp_state, DataLoader.store, EventLog.logger, D20Resolver.new(404))
	shop = SpeculatorShop.new(DataLoader.store)
	codebook = CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 3)
	active_campaign = CampaignState.new(DataLoader.store, EventLog.logger)
	active_campaign.start_new_run("TESSA", "CLARA")

	active_scout_door_id = ""
	_pending_blind_touch_node_id = ""
	doorway_modal_scrim.visible = false
	doorway_modal.visible = false
	camp_overlay.visible = false
	shop_overlay.visible = false
	roll_tray_overlay.visible = false
	if npc_overlay != null:
		npc_overlay.visible = false
	last_status_message = "Zone 0: North Lock-Gate. Scout doors or scavenge crates."
	refresh_all()


func setup_campaign_session(campaign: CampaignState, map_path: String = DEFAULT_MAP_PATH) -> void:
	if campaign == null:
		setup_floor_session(map_path)
		return
	DataLoader.ensure_loaded()
	active_campaign = campaign
	ldtk_map = LdtkMap.new()
	ldtk_map.load_from_file(map_path)

	var exp_state := campaign.build_exploration_state()
	engine = ExplorationEngine.new(ldtk_map, exp_state, DataLoader.store, campaign.event_logger, D20Resolver.new(404))
	shop = campaign.shop
	codebook = campaign.codebook

	active_scout_door_id = ""
	_pending_blind_touch_node_id = ""
	doorway_modal_scrim.visible = false
	doorway_modal.visible = false
	camp_overlay.visible = false
	shop_overlay.visible = false
	roll_tray_overlay.visible = false
	if npc_overlay != null:
		npc_overlay.visible = false
	var lead_prof := DataLoader.get_playable_lead(campaign.lead_id)
	var opening := DataLoader.get_opening(campaign.lead_id)
	last_status_message = "%s: \"%s\" (%s)." % [
		String(lead_prof.get("display_name", campaign.lead_id)),
		String(opening.get("opening_title", "Dry Sluices")),
		String(opening.get("spawn_label", "Lock-Gate")),
	]
	refresh_all()


func open_npc_encounter(encounter_id: String = "NPC_SLUICE_SCAVENGER") -> bool:
	if npc_overlay == null:
		return false
	if active_campaign == null:
		active_campaign = CampaignState.new(DataLoader.store, EventLog.logger)
		active_campaign.start_new_run("TESSA", "CLARA")
	return npc_overlay.open_encounter(encounter_id, active_campaign)


func _on_npc_encounter_resolved(res: Dictionary) -> void:
	if engine != null and active_campaign != null:
		engine.state.salvage_count = active_campaign.salvage_count
		engine.state.room_exposure = active_campaign.room_exposure
		for flag in active_campaign.sold_intel_flags:
			engine.state.record_rumor_intel(flag, "NPC_ENCOUNTER")
		engine.state.known_mortal_names = active_campaign.known_mortal_names.duplicate()
	var eff: Dictionary = res.get("applied_effects", {})
	if not String(eff.get("recruited_companion_id", "")).is_empty():
		last_status_message = "Recruited %s into your Tampion watch!" % String(eff["recruited_companion_id"])
	elif not String(eff.get("revealed_mortal_name", "")).is_empty():
		last_status_message = "Learned Mortal True Name for %s!" % String(eff["revealed_mortal_name"])
	elif not eff.get("leaked_names", []).is_empty():
		last_status_message = "WARNING: Party name leaked into Tampion's rumor graph!"
	else:
		last_status_message = "NPC exchange closed cleanly."
	refresh_all()


func move_party(dir: Vector2i) -> Dictionary:
	if engine == null:
		return {}
	var res := engine.move_step(dir)
	if bool(res.get("triggered_zero_gaze_ambush", false)):
		last_status_message = "!FORGED TRAIL AMBUSH! 0-Gaze encounter queued!"
	elif bool(res.get("stepped_water", false)):
		last_status_message = "SPLASH! Water ripple alerted room Listeners."
	elif not res.get("alerted_patrol_ids", []).is_empty():
		last_status_message = "SPRINT NOISE! Listeners pre-alerted in adjacent rooms."
	elif bool(res.get("moved", false)):
		last_status_message = "Moved (%s) to (%d,%d)." % [engine.state.pace, engine.state.party_cell.x, engine.state.party_cell.y]
	else:
		last_status_message = "Blocked by wall."
	refresh_all()
	return res


func open_doorway_scout(door_id: String = "") -> Dictionary:
	if engine == null:
		return {"ok": false}
	var resolved_id := door_id
	if resolved_id.is_empty():
		var adj := engine.get_adjacent_doorway()
		if adj.is_empty():
			var all_doors := ldtk_map.get_entities(engine.state.current_room_id, "Doorway")
			if not all_doors.is_empty():
				adj = all_doors[0]
		if adj.is_empty():
			last_status_message = "No doorway in reach."
			refresh_all()
			return {"ok": false}
		resolved_id = String(adj["fields"].get("door_id", ""))

	var report := engine.scout_doorway(resolved_id)
	if not bool(report.get("ok", false)):
		return report

	active_scout_door_id = resolved_id
	pre_breach_lock_front = true
	pre_breach_flash_sign = false

	var target_room := ldtk_map.get_room(String(report["target_room_id"]))
	var target_name := String(target_room.get("fields", {}).get("display_name", report["target_room_id"]))
	door_title_label.text = "DOORWAY SCOUT: %s" % target_name.to_upper()
	var listen_txt := "; ".join(PackedStringArray(report["listen_cues"]))
	if bool(report.get("acoustic_ear_confirmed", false)):
		listen_txt += " [ACOUSTIC EAR: BELL-EAR!]"
	door_listen_label.text = "[LISTEN]: %s" % listen_txt
	door_peek_label.text = "[PEEK]: %s" % "; ".join(PackedStringArray(report["peek_cues"]))
	_refresh_doorway_modal_buttons()

	doorway_modal_scrim.visible = true
	doorway_modal.visible = true
	last_status_message = "Scouted %s. Ready for Turn 1 pre-breach setup." % target_name
	refresh_all()
	return report


func breach_scouted_door() -> Dictionary:
	if engine == null or active_scout_door_id.is_empty():
		return {"ok": false}
	var pre_gaze: Dictionary = {}
	if pre_breach_lock_front:
		pre_gaze = {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_02",
		}
	var pre_sign: Dictionary = {}
	if pre_breach_flash_sign:
		pre_sign = CommandChannel.make_bluff_key_sign("COMPANION_A")

	var res := engine.breach_doorway(active_scout_door_id, pre_gaze, pre_sign)
	active_scout_door_id = ""
	doorway_modal_scrim.visible = false
	doorway_modal.visible = false
	if bool(res.get("ok", false)):
		last_status_message = "Breached into %s (Pre-Lock Gaze armed)." % String(res["to_room_id"])
	refresh_all()
	return res


func trigger_scavenge(mode: String, node_id: String = "") -> Dictionary:
	if engine == null:
		return {"ok": false}
	var resolved_id := node_id
	if resolved_id.is_empty():
		var adj := engine.get_adjacent_scavenge_node()
		if adj.is_empty():
			var all_nodes := ldtk_map.get_entities(engine.state.current_room_id, "ScavengeNode")
			if not all_nodes.is_empty():
				adj = all_nodes[0]
		if adj.is_empty():
			last_status_message = "No scavenge container in this room."
			refresh_all()
			return {"ok": false}
		resolved_id = String(adj["fields"].get("node_id", ""))

	if mode == ExplorationEngine.SCAVENGE_BLIND_TOUCH:
		if engine.state.scavenged_nodes.has(resolved_id):
			last_status_message = "Container already scavenged."
			refresh_all()
			return {"ok": false, "reason": "ALREADY_SCAVENGED"}
		var req := engine.build_blind_touch_request(resolved_id)
		_pending_blind_touch_node_id = resolved_id
		roll_tray_overlay.open_check(req, engine.d20_resolver, engine.event_logger)
		return req

	var res := engine.scavenge_node(resolved_id, mode)
	if bool(res.get("ok", false)):
		last_status_message = "%s: +%d SLV gained." % [mode, int(res.get("salvage_gained", 0))]
	else:
		last_status_message = "Scavenge blocked: %s" % String(res.get("reason", ""))
	refresh_all()
	return res


func open_shop_alcove() -> void:
	if engine == null or shop == null:
		return
	shop_overlay.open_alcove(shop, engine.state, engine.d20_resolver, engine.event_logger, roll_tray_overlay, codebook)
	refresh_all()


func open_blackout_camp() -> Dictionary:
	if engine == null or camp_overlay == null:
		return {"ok": false}
	var res := camp_overlay.open_camp(engine.state, codebook, engine.event_logger)
	if not bool(res.get("ok", false)):
		last_status_message = "Camp blocked: %s" % String(res.get("reason", ""))
		refresh_all()
	return res


func _on_camp_broken(summary: Dictionary) -> void:
	if bool(summary.get("ambush_armed", false)):
		last_status_message = "!POST-CAMP AMBUSH ARMED (%s)!" % String(summary.get("ambush_reason", ""))
	else:
		last_status_message = "Camp broken. Exposure +%d, Noise %d." % [
			int(summary.get("total_exposure_added", 0)),
			int(summary.get("camp_noise", 0)),
		]
	refresh_all()


func refresh_all() -> void:
	if engine == null or ldtk_map == null:
		return
	var st := engine.state
	pace_btn.text = "PACE: %s" % st.pace
	point_btn.text = "PT:%s" % _short_unit(String(st.marching_watch[ExplorationState.WATCH_POINT]))
	rear_btn.text = "RR:%s" % _short_unit(String(st.marching_watch[ExplorationState.WATCH_REARGUARD]))
	listen_btn.text = "LS:%s" % _short_unit(String(st.marching_watch[ExplorationState.WATCH_LISTENER]))
	salvage_label.text = "SLV:%02d" % st.salvage_count

	var room := ldtk_map.get_room(st.current_room_id)
	room_label.text = String(room.get("fields", {}).get("display_name", st.current_room_id))

	map_view.update_view(ldtk_map, st)
	sketch_card.update_sketch(st.current_room_id, st.hand_drawn_map)

	var exp_txt := "QUIET" if st.room_exposure == 0 else "ALERT(%d)" % st.room_exposure
	var pause_txt := " | PAUSED" if st.patrols_paused_in_alcove else ""
	gear_summary_label.text = "LAMP:%s%s\nCHALK:%d  TWINE:%d  PINS:%d\nSKETCHED: %d/6 ROOMS" % [
		exp_txt,
		pause_txt,
		st.get_item_uses("WAXED_CHALK"),
		st.get_item_uses("KNOTTED_TWINE"),
		st.get_item_uses("IRON_FORGERY_PINS"),
		st.hand_drawn_map.size(),
	]

	var pending_txt := ""
	if not st.pending_combat_setup.is_empty():
		if bool(st.pending_combat_setup.get("is_zero_gaze_ambush", false)):
			pending_txt = "\n!0-GAZE AMBUSH QUEUED!"
		else:
			pending_txt = "\nPRE-BREACH GAZE ARMED"
	sensory_feed_label.text = last_status_message + pending_txt
	bottom_status_label.text = "POS:(%d,%d)" % [st.party_cell.x, st.party_cell.y]


func _on_roll_tray_resolved(result: Dictionary) -> void:
	if _pending_blind_touch_node_id.is_empty() or engine == null:
		return
	if String(result.get("trigger_category", "")) != D20Resolver.TRIGGER_EXPLORATION_GAMBLE:
		return
	var nid := _pending_blind_touch_node_id
	_pending_blind_touch_node_id = ""
	var res := engine.apply_blind_touch_roll_result(nid, result)
	if bool(res.get("succeeded", false)):
		last_status_message = "BLIND-TOUCH %s: +%d SLV!" % [String(res["outcome"]), int(res["salvage_gained"])]
	else:
		last_status_message = "BLIND-TOUCH TRAP SPRUNG! -%d HP" % int(res["damage_taken"])
	refresh_all()


func _refresh_doorway_modal_buttons() -> void:
	door_lock_gaze_btn.text = "[%s] LOCK GAZE: FRONT" % ("X" if pre_breach_lock_front else " ")
	door_flash_sign_btn.text = "[%s] FLASH SIGN" % ("X" if pre_breach_flash_sign else " ")


func _build_themes() -> void:
	_dark_theme = Theme.new()
	_dark_theme.default_font_size = 8
	_dark_theme.set_font_size("font_size", "Button", 7)
	_dark_theme.set_stylebox("normal", "Button", _btn_box(Color(0.16, 0.17, 0.20, 1.0), Color(0.46, 0.40, 0.30, 1.0)))
	_dark_theme.set_stylebox("hover", "Button", _btn_box(Color(0.26, 0.24, 0.19, 1.0), Color(0.96, 0.82, 0.42, 1.0)))
	_dark_theme.set_stylebox("pressed", "Button", _btn_box(Color(0.10, 0.11, 0.12, 1.0), Color(0.98, 0.88, 0.50, 1.0)))
	_dark_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_dark_theme.set_color("font_color", "Button", Color(0.92, 0.88, 0.78, 1.0))
	_dark_theme.set_color("font_hover_color", "Button", Color(1.0, 0.94, 0.68, 1.0))

	_paper_theme = Theme.new()
	_paper_theme.default_font_size = 8
	_paper_theme.set_font_size("font_size", "Button", 7)
	theme = _dark_theme


func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.position = Vector2.ZERO
	bg.size = VIEWPORT_SIZE
	bg.color = Color(0.05, 0.06, 0.08, 1.0)
	add_child(bg)

	# Top 22px Strip: Pace + Marching Watch + Salvage + Room
	var top_bar := Panel.new()
	top_bar.position = Vector2(0.0, 0.0)
	top_bar.size = Vector2(480.0, 22.0)
	top_bar.add_theme_stylebox_override("panel", _flat_box(Color(0.09, 0.09, 0.11, 1.0), Color(0.32, 0.28, 0.20, 1.0)))
	add_child(top_bar)

	pace_btn = _make_button("PACE: CREEP", Vector2(4.0, 4.0), Vector2(68.0, 14.0), _dark_theme)
	pace_btn.pressed.connect(func() -> void:
		engine.toggle_pace()
		refresh_all()
	)
	top_bar.add_child(pace_btn)

	point_btn = _make_button("PT:PROTAG", Vector2(75.0, 4.0), Vector2(72.0, 14.0), _dark_theme)
	point_btn.pressed.connect(_cycle_watch_role.bind(ExplorationState.WATCH_POINT))
	top_bar.add_child(point_btn)

	rear_btn = _make_button("RR:COMP_A", Vector2(149.0, 4.0), Vector2(72.0, 14.0), _dark_theme)
	rear_btn.pressed.connect(_cycle_watch_role.bind(ExplorationState.WATCH_REARGUARD))
	top_bar.add_child(rear_btn)

	listen_btn = _make_button("LS:COMP_B", Vector2(223.0, 4.0), Vector2(72.0, 14.0), _dark_theme)
	listen_btn.pressed.connect(_cycle_watch_role.bind(ExplorationState.WATCH_LISTENER))
	top_bar.add_child(listen_btn)

	salvage_label = _make_label("SLV:03", Vector2(299.0, 5.0), Vector2(46.0, 12.0), Color(0.98, 0.82, 0.36, 1.0), _dark_theme)
	top_bar.add_child(salvage_label)

	room_label = _make_label("North Lock-Gate", Vector2(348.0, 5.0), Vector2(128.0, 12.0), Color(0.90, 0.86, 0.76, 1.0), _dark_theme)
	room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	room_label.clip_text = true
	top_bar.add_child(room_label)

	# Left 276x222 Top-Down Dungeon Stage
	map_container = Panel.new()
	map_container.position = Vector2(0.0, 22.0)
	map_container.size = Vector2(276.0, 222.0)
	map_container.clip_contents = true
	map_container.add_theme_stylebox_override("panel", _flat_box(Color(0.05, 0.06, 0.08, 1.0), Color(0.24, 0.22, 0.18, 1.0)))
	add_child(map_container)

	map_view = ExplorationMapView.new()
	# Center 12x9 (192x144) room inside 276x222 panel -> (42, 39)
	map_view.position = Vector2(42.0, 39.0)
	map_container.add_child(map_view)

	# Right 204x222 Hand-Drawn Sketch & Sensory Feed Panel
	var right_panel := Panel.new()
	right_panel.position = Vector2(276.0, 22.0)
	right_panel.size = Vector2(204.0, 222.0)
	right_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.08, 0.08, 0.10, 1.0), Color(0.28, 0.24, 0.18, 1.0)))
	add_child(right_panel)

	sketch_card = HandDrawnSketchCard.new()
	sketch_card.position = Vector2(4.0, 4.0)
	sketch_card.size = Vector2(196.0, 102.0)
	right_panel.add_child(sketch_card)

	gear_summary_label = _make_label("", Vector2(6.0, 110.0), Vector2(192.0, 44.0), Color(0.88, 0.84, 0.72, 1.0), _dark_theme)
	gear_summary_label.add_theme_font_size_override("font_size", 7)
	right_panel.add_child(gear_summary_label)

	var sep := ColorRect.new()
	sep.position = Vector2(6.0, 156.0)
	sep.size = Vector2(192.0, 1.0)
	sep.color = Color(0.32, 0.28, 0.20, 1.0)
	right_panel.add_child(sep)

	sensory_feed_label = _make_label("", Vector2(6.0, 160.0), Vector2(192.0, 58.0), Color(0.96, 0.84, 0.44, 1.0), _dark_theme)
	sensory_feed_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sensory_feed_label.add_theme_font_size_override("font_size", 7)
	right_panel.add_child(sensory_feed_label)

	# Bottom 26px Contextual Action Bar
	var bottom_bar := Panel.new()
	bottom_bar.position = Vector2(0.0, 244.0)
	bottom_bar.size = Vector2(480.0, 26.0)
	bottom_bar.add_theme_stylebox_override("panel", _flat_box(Color(0.09, 0.09, 0.11, 1.0), Color(0.32, 0.28, 0.20, 1.0)))
	add_child(bottom_bar)

	lamp_btn = _make_button("LAMP", Vector2(4.0, 6.0), Vector2(38.0, 14.0), _dark_theme)
	lamp_btn.pressed.connect(func() -> void: trigger_scavenge(ExplorationEngine.SCAVENGE_LAMP_SWEEP))
	bottom_bar.add_child(lamp_btn)

	probe_btn = _make_button("PROBE", Vector2(44.0, 6.0), Vector2(42.0, 14.0), _dark_theme)
	probe_btn.pressed.connect(func() -> void: trigger_scavenge(ExplorationEngine.SCAVENGE_PROBE_AND_TAP))
	bottom_bar.add_child(probe_btn)

	touch_btn = _make_button("TOUCH", Vector2(88.0, 6.0), Vector2(42.0, 14.0), _dark_theme)
	touch_btn.pressed.connect(func() -> void: trigger_scavenge(ExplorationEngine.SCAVENGE_BLIND_TOUCH))
	bottom_bar.add_child(touch_btn)

	mark_btn = _make_button("MARK", Vector2(132.0, 6.0), Vector2(38.0, 14.0), _dark_theme)
	mark_btn.pressed.connect(func() -> void:
		var r := engine.place_breadcrumb(ExplorationEngine.BREADCRUMB_CHALK)
		last_status_message = "Placed Waxed Chalk arrow." if bool(r.get("ok", false)) else "Out of chalk!"
		refresh_all()
	)
	bottom_bar.add_child(mark_btn)

	scout_btn = _make_button("SCOUT", Vector2(172.0, 6.0), Vector2(42.0, 14.0), _dark_theme)
	scout_btn.pressed.connect(func() -> void: open_doorway_scout())
	bottom_bar.add_child(scout_btn)

	sketch_btn = _make_button("SKETCH", Vector2(216.0, 6.0), Vector2(46.0, 14.0), _dark_theme)
	sketch_btn.pressed.connect(func() -> void:
		engine.sketch_current_room()
		last_status_message = "Sketched %s onto parchment." % engine.state.current_room_id
		refresh_all()
	)
	bottom_bar.add_child(sketch_btn)

	shop_btn = _make_button("FACTOR", Vector2(264.0, 6.0), Vector2(46.0, 14.0), _dark_theme)
	shop_btn.pressed.connect(open_shop_alcove)
	bottom_bar.add_child(shop_btn)

	camp_btn = _make_button("CAMP", Vector2(312.0, 6.0), Vector2(38.0, 14.0), _dark_theme)
	camp_btn.pressed.connect(func() -> void: open_blackout_camp())
	bottom_bar.add_child(camp_btn)

	npc_btn = _make_button("NPC", Vector2(352.0, 6.0), Vector2(34.0, 14.0), _dark_theme)
	npc_btn.pressed.connect(func() -> void: open_npc_encounter("NPC_SLUICE_SCAVENGER"))
	bottom_bar.add_child(npc_btn)

	bottom_status_label = _make_label("POS:(2,1)", Vector2(390.0, 7.0), Vector2(86.0, 12.0), Color(0.76, 0.78, 0.82, 1.0), _dark_theme)
	bottom_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bottom_status_label.set_deferred("size", Vector2(86.0, 12.0))
	bottom_bar.add_child(bottom_status_label)

	# Centered Doorway Scouting Modal (UI_WIREFRAMES.md Section 1)
	_build_doorway_modal()

	# Mounted Overlays
	camp_overlay = BlackoutCampScene.new()
	camp_overlay.camp_broken.connect(_on_camp_broken)
	add_child(camp_overlay)

	roll_tray_overlay = RollTrayOverlay.new()
	roll_tray_overlay.check_resolved.connect(_on_roll_tray_resolved)
	add_child(roll_tray_overlay)

	shop_overlay = SpeculatorShopOverlay.new()
	shop_overlay.closed.connect(refresh_all)
	shop_overlay.item_purchased.connect(func(_r: Dictionary) -> void: refresh_all())
	add_child(shop_overlay)

	npc_overlay = NpcEncounterOverlay.new()
	npc_overlay.z_index = 18
	npc_overlay.encounter_resolved.connect(_on_npc_encounter_resolved)
	add_child(npc_overlay)


func _build_doorway_modal() -> void:
	doorway_modal_scrim = ColorRect.new()
	doorway_modal_scrim.position = Vector2.ZERO
	doorway_modal_scrim.size = VIEWPORT_SIZE
	doorway_modal_scrim.color = Color(0.02, 0.02, 0.04, 0.76)
	doorway_modal_scrim.z_index = 12
	doorway_modal_scrim.visible = false
	doorway_modal_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(doorway_modal_scrim)

	doorway_modal = Panel.new()
	doorway_modal.position = Vector2(74.0, 53.0)
	doorway_modal.size = Vector2(332.0, 164.0)
	doorway_modal.z_index = 13
	doorway_modal.visible = false
	doorway_modal.add_theme_stylebox_override("panel", _flat_box(Color(0.11, 0.11, 0.13, 1.0), Color(0.68, 0.56, 0.30, 1.0), 2))
	add_child(doorway_modal)

	var hbg := ColorRect.new()
	hbg.position = Vector2(2.0, 2.0)
	hbg.size = Vector2(328.0, 20.0)
	hbg.color = Color(0.16, 0.14, 0.11, 1.0)
	doorway_modal.add_child(hbg)

	door_title_label = _make_label("DOORWAY SCOUT", Vector2(8.0, 5.0), Vector2(316.0, 12.0), Color(0.98, 0.90, 0.64, 1.0), _dark_theme)
	doorway_modal.add_child(door_title_label)

	door_listen_label = _make_label("[LISTEN]:", Vector2(10.0, 28.0), Vector2(312.0, 32.0), Color(0.92, 0.86, 0.72, 1.0), _dark_theme)
	door_listen_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	doorway_modal.add_child(door_listen_label)

	door_peek_label = _make_label("[PEEK]:", Vector2(10.0, 64.0), Vector2(312.0, 32.0), Color(0.76, 0.86, 0.94, 1.0), _dark_theme)
	door_peek_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	doorway_modal.add_child(door_peek_label)

	var rule := ColorRect.new()
	rule.position = Vector2(8.0, 102.0)
	rule.size = Vector2(316.0, 1.0)
	rule.color = Color(0.42, 0.36, 0.24, 1.0)
	doorway_modal.add_child(rule)

	doorway_modal.add_child(_make_label("PRE-BREACH SETUP (1 FREE SIGN):", Vector2(10.0, 107.0), Vector2(312.0, 11.0), Color(0.96, 0.78, 0.36, 1.0), _dark_theme))

	door_lock_gaze_btn = _make_button("[X] LOCK GAZE: FRONT", Vector2(10.0, 122.0), Vector2(126.0, 15.0), _dark_theme)
	door_lock_gaze_btn.pressed.connect(func() -> void:
		pre_breach_lock_front = not pre_breach_lock_front
		_refresh_doorway_modal_buttons()
	)
	doorway_modal.add_child(door_lock_gaze_btn)

	door_flash_sign_btn = _make_button("[ ] FLASH SIGN", Vector2(140.0, 122.0), Vector2(92.0, 15.0), _dark_theme)
	door_flash_sign_btn.pressed.connect(func() -> void:
		pre_breach_flash_sign = not pre_breach_flash_sign
		_refresh_doorway_modal_buttons()
	)
	doorway_modal.add_child(door_flash_sign_btn)

	door_breach_btn = _make_button("[ BREACH ]", Vector2(236.0, 122.0), Vector2(86.0, 15.0), _dark_theme)
	door_breach_btn.pressed.connect(func() -> void: breach_scouted_door())
	doorway_modal.add_child(door_breach_btn)

	door_back_btn = _make_button("[ BACK ]", Vector2(236.0, 141.0), Vector2(86.0, 15.0), _dark_theme)
	door_back_btn.pressed.connect(func() -> void:
		doorway_modal_scrim.visible = false
		doorway_modal.visible = false
	)
	doorway_modal.add_child(door_back_btn)


func _cycle_watch_role(role: String) -> void:
	if engine == null or engine.state.party_order.is_empty():
		return
	var cur := String(engine.state.marching_watch.get(role, ""))
	var idx := engine.state.party_order.find(cur)
	var next_uid := engine.state.party_order[(idx + 1) % engine.state.party_order.size()]
	engine.assign_marching_watch(role, next_uid)
	refresh_all()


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


func _flat_box(bg: Color, border: Color, border_w: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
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
