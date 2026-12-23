class_name ApotheosisOverlay
extends Control
## 480x270 Glass Belfry Crucible & Ending Epilogue Overlay.
## Wires ApotheosisEngine + RollTrayOverlay to let players overwrite all 4 Altar Pillars,
## adjust ally Witness Gaze (or turn backs for Joram's Fifth Throne: The Tare),
## attempt the Naming Turn d20 check or Quiet Abort, and view the Ending Epilogue card
## loaded strictly from /data/apotheosis_ritual.json.
## Zero ScrollContainers and zero Sanity/Nerve/Doubt progress bars.

signal ending_reached(ending_result: Dictionary)
signal return_to_title_requested()
signal overlay_closed()

const VIEWPORT_SIZE := Vector2(480.0, 270.0)
const MODAL_RECT := Rect2(14.0, 12.0, 452.0, 246.0)

var apotheosis_engine: ApotheosisEngine
var active_campaign: CampaignState
var active_codebook: CodebookLedger
var active_exp_state: ExplorationState
var allies_witnessing: bool = true
var last_ending_result: Dictionary = {}

var _dark_theme: Theme
var _scrim: ColorRect
var _modal: Panel
var _ritual_view: Control
var _epilogue_view: Control
var _roll_tray: RollTrayOverlay

var _header_stats_lbl: Label
var _status_strip_lbl: Label
var _gaze_toggle_btn: Button
var _burn_pass_btn: Button
var _pillar_cards: Dictionary = {} # slot_id -> {panel, title, word, ink, btn}
var _std_req_lbl: Label
var _std_btn: Button
var _tare_req_lbl: Label
var _tare_btn: Button
var _abort_req_lbl: Label
var _abort_btn: Button
var _feedback_lbl: Label
var _close_btn: Button

var _ep_title_lbl: Label
var _ep_sub_lbl: Label
var _ep_body_lbl: Label
var _ep_stats_lbl: Label
var _ep_title_btn: Button
var _ep_keep_btn: Button

var _pending_roll_kind: String = "" # "PILLAR", "STANDARD", "TARE"
var _pending_pillar_slot: String = ""


func _ready() -> void:
	custom_minimum_size = VIEWPORT_SIZE
	size = VIEWPORT_SIZE
	_build_theme()
	_build_ui()
	visible = false


func _build_theme() -> void:
	_dark_theme = Theme.new()
	_dark_theme.default_font_size = 8
	_dark_theme.set_font_size("font_size", "Button", 7)
	_dark_theme.set_stylebox("normal", "Button", _btn_box(Color(0.15, 0.16, 0.20, 1.0), Color(0.46, 0.40, 0.30, 1.0)))
	_dark_theme.set_stylebox("hover", "Button", _btn_box(Color(0.24, 0.22, 0.18, 1.0), Color(0.94, 0.80, 0.42, 1.0)))
	_dark_theme.set_stylebox("pressed", "Button", _btn_box(Color(0.10, 0.11, 0.13, 1.0), Color(0.98, 0.86, 0.48, 1.0)))
	_dark_theme.set_stylebox("disabled", "Button", _btn_box(Color(0.10, 0.10, 0.12, 0.78), Color(0.24, 0.24, 0.27, 0.80)))
	_dark_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_dark_theme.set_color("font_color", "Button", Color(0.92, 0.88, 0.78, 1.0))
	_dark_theme.set_color("font_hover_color", "Button", Color(1.0, 0.94, 0.68, 1.0))
	_dark_theme.set_color("font_disabled_color", "Button", Color(0.45, 0.45, 0.48, 1.0))
	theme = _dark_theme


func _build_ui() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(0.02, 0.02, 0.04, 0.84)
	_scrim.size = VIEWPORT_SIZE
	add_child(_scrim)

	_modal = Panel.new()
	_modal.position = MODAL_RECT.position
	_modal.size = MODAL_RECT.size
	_modal.add_theme_stylebox_override("panel", _flat_box(Color(0.08, 0.09, 0.12, 1.0), Color(0.84, 0.68, 0.34, 1.0), 2))
	add_child(_modal)

	_build_ritual_view()
	_build_epilogue_view()

	_roll_tray = RollTrayOverlay.new()
	_roll_tray.z_index = 25
	_roll_tray.check_resolved.connect(_on_roll_tray_resolved)
	add_child(_roll_tray)


func _build_ritual_view() -> void:
	_ritual_view = Control.new()
	_ritual_view.size = MODAL_RECT.size
	_modal.add_child(_ritual_view)

	_ritual_view.add_child(_make_label(Vector2(10.0, 6.0), Vector2(190.0, 14.0), "GLASS BELFRY — THE ASSIZE", 9, Color(0.98, 0.86, 0.46)))
	_header_stats_lbl = _make_label(Vector2(202.0, 7.0), Vector2(240.0, 12.0), "WEIGHT: 0/2 | SHATTER: 0/2 | DC 26", 7, Color(0.82, 0.86, 0.94), HORIZONTAL_ALIGNMENT_RIGHT)
	_ritual_view.add_child(_header_stats_lbl)

	var div1 := ColorRect.new()
	div1.color = Color(0.42, 0.34, 0.20, 0.9)
	div1.position = Vector2(10.0, 22.0)
	div1.size = Vector2(432.0, 1.0)
	_ritual_view.add_child(div1)

	# Squad & Witness Stance controls
	_status_strip_lbl = _make_label(Vector2(10.0, 27.0), Vector2(218.0, 16.0), "", 7, Color(0.86, 0.84, 0.78))
	_ritual_view.add_child(_status_strip_lbl)

	_gaze_toggle_btn = _make_button(Vector2(230.0, 25.0), Vector2(114.0, 16.0), "GAZE: WITNESSING", 7)
	_gaze_toggle_btn.pressed.connect(func() -> void: set_allies_gaze_witnessing(not allies_witnessing))
	_ritual_view.add_child(_gaze_toggle_btn)

	_burn_pass_btn = _make_button(Vector2(348.0, 25.0), Vector2(94.0, 16.0), "BURN PASSES", 7)
	_burn_pass_btn.pressed.connect(func() -> void: burn_all_passphrases())
	_ritual_view.add_child(_burn_pass_btn)

	# 4 Altar Pillars (HOLD, BREAK, SHIFT, TOOL)
	_ritual_view.add_child(_make_label(Vector2(10.0, 45.0), Vector2(432.0, 11.0), "STEP I: OVERWRITE ALL 4 ALTAR PILLARS (BURNED SLOTS REQUIRE d20 BYPASS)", 7, Color(0.92, 0.76, 0.42)))

	var px := 10.0
	for slot_id in CodebookLedger.TACTICAL_SLOTS:
		var card := Panel.new()
		card.position = Vector2(px, 58.0)
		card.size = Vector2(104.0, 52.0)
		card.add_theme_stylebox_override("panel", _flat_box(Color(0.11, 0.12, 0.15, 1.0), Color(0.36, 0.34, 0.30, 1.0), 1))
		_ritual_view.add_child(card)

		var t_lbl := _make_label(Vector2(4.0, 3.0), Vector2(96.0, 11.0), slot_id, 8, Color(0.96, 0.88, 0.64), HORIZONTAL_ALIGNMENT_CENTER)
		card.add_child(t_lbl)

		var w_lbl := _make_label(Vector2(4.0, 14.0), Vector2(96.0, 10.0), "", 7, Color(0.76, 0.80, 0.86), HORIZONTAL_ALIGNMENT_CENTER)
		w_lbl.clip_text = true
		card.add_child(w_lbl)

		var i_lbl := _make_label(Vector2(4.0, 23.0), Vector2(96.0, 10.0), "CLEAN", 7, Color(0.66, 0.88, 0.66), HORIZONTAL_ALIGNMENT_CENTER)
		card.add_child(i_lbl)

		var s_id := slot_id
		var btn := _make_button(Vector2(6.0, 34.0), Vector2(92.0, 14.0), "OVERWRITE", 7)
		btn.pressed.connect(func() -> void: _on_pillar_button_pressed(s_id))
		card.add_child(btn)

		_pillar_cards[slot_id] = {
			"panel": card,
			"title": t_lbl,
			"word": w_lbl,
			"ink": i_lbl,
			"btn": btn,
		}
		px += 109.0

	# 3 Final Assize Ending Rows
	_ritual_view.add_child(_make_label(Vector2(10.0, 115.0), Vector2(432.0, 11.0), "STEP II: CLAIM THE THRONE OR BREAK THE SHUTTER", 7, Color(0.92, 0.76, 0.42)))

	# Row 1: Standard Ascension
	var r1 := _make_ending_row(128.0, "THE NEW WITNESS (ASCENSION)", "[ ASCEND (d20) ]", func() -> void: _on_ending_button_pressed("STANDARD"))
	_std_req_lbl = r1["req"]
	_std_btn = r1["btn"]

	# Row 2: Fifth Throne (The Tare)
	var r2 := _make_ending_row(152.0, "THE FIFTH THRONE: THE TARE", "[ TARE (d20) ]", func() -> void: _on_ending_button_pressed("TARE"))
	_tare_req_lbl = r2["req"]
	_tare_btn = r2["btn"]

	# Row 3: Quiet Abort
	var r3 := _make_ending_row(176.0, "THE QUIET ABORT (SHATTER SHUTTER)", "[ SHATTER SHUTTER ]", func() -> void: trigger_quiet_abort())
	_abort_req_lbl = r3["req"]
	_abort_btn = r3["btn"]

	# Feedback + Leave button
	_feedback_lbl = _make_label(Vector2(10.0, 203.0), Vector2(432.0, 14.0), "Carry >=2 Anchor Weight (or >=2 Shattered Anchors) to trigger the Assize.", 7, Color(0.98, 0.80, 0.38))
	_feedback_lbl.clip_text = true
	_ritual_view.add_child(_feedback_lbl)

	_close_btn = _make_button(Vector2(334.0, 221.0), Vector2(108.0, 18.0), "[ LEAVE BELFRY ]", 7)
	_close_btn.pressed.connect(func() -> void: close_overlay())
	_ritual_view.add_child(_close_btn)


func _make_ending_row(y_pos: float, title_txt: String, btn_txt: String, cb: Callable) -> Dictionary:
	var row := Panel.new()
	row.position = Vector2(10.0, y_pos)
	row.size = Vector2(432.0, 21.0)
	row.add_theme_stylebox_override("panel", _flat_box(Color(0.10, 0.11, 0.14, 1.0), Color(0.32, 0.32, 0.38, 1.0), 1))
	_ritual_view.add_child(row)

	var t_lbl := _make_label(Vector2(6.0, 2.0), Vector2(168.0, 17.0), title_txt, 7, Color(0.96, 0.90, 0.74))
	t_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(t_lbl)

	var req_lbl := _make_label(Vector2(174.0, 2.0), Vector2(146.0, 17.0), "", 7, Color(0.76, 0.80, 0.86), HORIZONTAL_ALIGNMENT_RIGHT)
	req_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	req_lbl.clip_text = true
	row.add_child(req_lbl)

	var btn := _make_button(Vector2(324.0, 3.0), Vector2(104.0, 15.0), btn_txt, 7)
	btn.pressed.connect(cb)
	row.add_child(btn)

	return {"row": row, "req": req_lbl, "btn": btn}


func _build_epilogue_view() -> void:
	_epilogue_view = Control.new()
	_epilogue_view.size = MODAL_RECT.size
	_epilogue_view.visible = false
	_modal.add_child(_epilogue_view)

	var eyebrow := _make_label(Vector2(12.0, 10.0), Vector2(428.0, 12.0), "TAMPION — THE UNCLAIMED ASSIZE RESOLVED", 7, Color(0.78, 0.72, 0.56), HORIZONTAL_ALIGNMENT_CENTER)
	_epilogue_view.add_child(eyebrow)

	_ep_title_lbl = _make_label(Vector2(12.0, 24.0), Vector2(428.0, 20.0), "THE NEW WITNESS", 13, Color(0.98, 0.86, 0.44), HORIZONTAL_ALIGNMENT_CENTER)
	_epilogue_view.add_child(_ep_title_lbl)

	_ep_sub_lbl = _make_label(Vector2(12.0, 44.0), Vector2(428.0, 12.0), "", 8, Color(0.76, 0.84, 0.94), HORIZONTAL_ALIGNMENT_CENTER)
	_epilogue_view.add_child(_ep_sub_lbl)

	var body_box := Panel.new()
	body_box.position = Vector2(16.0, 62.0)
	body_box.size = Vector2(420.0, 114.0)
	body_box.add_theme_stylebox_override("panel", _flat_box(Color(0.05, 0.06, 0.08, 1.0), Color(0.46, 0.38, 0.24, 1.0), 1))
	_epilogue_view.add_child(body_box)

	_ep_body_lbl = _make_label(Vector2(10.0, 10.0), Vector2(400.0, 94.0), "", 8, Color(0.92, 0.90, 0.84))
	_ep_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_box.add_child(_ep_body_lbl)

	_ep_stats_lbl = _make_label(Vector2(16.0, 184.0), Vector2(420.0, 18.0), "", 7, Color(0.84, 0.82, 0.72), HORIZONTAL_ALIGNMENT_CENTER)
	_epilogue_view.add_child(_ep_stats_lbl)

	_ep_title_btn = _make_button(Vector2(104.0, 212.0), Vector2(118.0, 20.0), "[ RETURN TO TITLE ]", 7)
	_ep_title_btn.pressed.connect(func() -> void:
		visible = false
		return_to_title_requested.emit()
	)
	_epilogue_view.add_child(_ep_title_btn)

	_ep_keep_btn = _make_button(Vector2(230.0, 212.0), Vector2(118.0, 20.0), "[ KEEP EXPLORING ]", 7)
	_ep_keep_btn.pressed.connect(func() -> void: close_overlay())
	_epilogue_view.add_child(_ep_keep_btn)


func open_crucible(
	campaign: CampaignState,
	codebook: CodebookLedger = null,
	exp_state: ExplorationState = null,
	engine: ApotheosisEngine = null
) -> void:
	DataLoader.ensure_loaded()
	active_campaign = campaign
	active_codebook = codebook if codebook != null else (campaign.codebook if campaign != null else null)
	active_exp_state = exp_state
	apotheosis_engine = engine if engine != null else ApotheosisEngine.new(DataLoader.store, D20Resolver.new(777), EventLog.logger)
	last_ending_result = {}
	_pending_roll_kind = ""
	_pending_pillar_slot = ""

	# Default Gaze stance: Joram starts ready for Fifth Throne (unwitnessed), other leads witnessing
	var is_joram := false
	if active_campaign != null:
		var lu: CombatUnit = active_campaign.party_units.get(active_campaign.lead_id, null)
		is_joram = lu != null and lu.has_trait("FIFTH_THRONE_INVERSION")
	allies_witnessing = not is_joram

	_ritual_view.visible = true
	_epilogue_view.visible = false
	_feedback_lbl.text = "Overwrite all 4 Altar Pillars, set Witness Gaze, then declare your Assize."
	_refresh_view()
	visible = true


func close_overlay() -> void:
	visible = false
	overlay_closed.emit()


func set_allies_gaze_witnessing(witnessing: bool) -> void:
	allies_witnessing = witnessing
	_feedback_lbl.text = "Allies lock solid Gaze on Protagonist." if witnessing else "Allies turn backs into dark (0 Gaze on Protagonist)."
	_refresh_view()


func burn_all_passphrases() -> int:
	if active_codebook == null:
		return 0
	var burned := 0
	while active_codebook.get_unused_passphrase_count() > 0:
		active_codebook.consume_passphrase("GLASS_BELFRY_ASH")
		burned += 1
	_feedback_lbl.text = "Burned %d Passphrase slip(s) to ash." % burned if burned > 0 else "No unused Passphrases remain."
	_refresh_view()
	return burned


func overwrite_pillar(slot_id: String, forced_bypass_roll: int = -1) -> Dictionary:
	if apotheosis_engine == null or active_campaign == null:
		return {"ok": false}
	var res := apotheosis_engine.overwrite_altar_pillar(slot_id, active_codebook, active_campaign.lead_id, forced_bypass_roll)
	if bool(res.get("ok", false)):
		_feedback_lbl.text = "Pillar %s overwritten (%d/4)." % [slot_id, apotheosis_engine.overwritten_pillars.size()]
	else:
		_feedback_lbl.text = "Pillar %s auto-countered! (%s)" % [slot_id, String(res.get("reason", ""))]
	_refresh_view()
	return res


func trigger_standard_ascension(forced_roll: int = -1) -> Dictionary:
	if apotheosis_engine == null or active_campaign == null:
		return {"ok": false}
	var cs := _build_crucible_combat_state()
	var res := apotheosis_engine.attempt_standard_ascension(active_campaign, cs, true, forced_roll)
	_handle_ending_attempt(res)
	return res


func trigger_fifth_throne(forced_roll: int = -1) -> Dictionary:
	if apotheosis_engine == null or active_campaign == null:
		return {"ok": false}
	var cs := _build_crucible_combat_state()
	var res := apotheosis_engine.attempt_fifth_throne_the_tare(active_campaign, cs, forced_roll)
	_handle_ending_attempt(res)
	return res


func trigger_quiet_abort() -> Dictionary:
	if apotheosis_engine == null or active_campaign == null:
		return {"ok": false}
	var res := apotheosis_engine.attempt_quiet_abort(active_campaign)
	_handle_ending_attempt(res)
	return res


func _build_crucible_combat_state() -> CombatState:
	var cs := CombatState.new()
	cs.district_id = "ZONE_4_GLASS_BELFRY"
	cs.room_id = "CRUCIBLE_ALTAR"
	cs.codebook = active_codebook if active_codebook != null else active_campaign.codebook
	cs.psychology = active_campaign.psychology
	cs.floor_knowledge = active_exp_state.floor_knowledge.duplicate(true) if active_exp_state != null else active_campaign.floor_knowledge.duplicate(true)
	for uid in active_campaign.party_order:
		var u: CombatUnit = active_campaign.party_units.get(uid, null)
		if u != null:
			cs.add_unit(u)
	if allies_witnessing:
		for comp in cs.get_living_companions():
			if not comp.is_blind and comp.base_gaze_locks > 0:
				cs.gaze_graph.set_gaze(comp, cs.protagonist_id)
	return cs


func _on_pillar_button_pressed(slot_id: String) -> void:
	if apotheosis_engine == null or active_codebook == null:
		return
	var slot_data := active_codebook.get_slot(slot_id)
	if String(slot_data.get("shout_ink", CodebookLedger.INK_BLACK)) == CodebookLedger.INK_BURNED_EAR:
		_pending_roll_kind = "PILLAR"
		_pending_pillar_slot = slot_id
		var bypass_dc := int(apotheosis_engine.config.get("burned_pillar_bypass_dc", 14))
		var req := {
			"check_id": "BYPASS_BURNED_PILLAR_%s" % slot_id,
			"title": "BYPASS BURNED PILLAR: %s" % slot_id,
			"actor_id": active_campaign.lead_id,
			"trigger_category": D20Resolver.TRIGGER_COMBAT_IMPROVISATION,
			"target_dc": bypass_dc,
			"modifiers": [] as Array[Dictionary],
		}
		_roll_tray.open_check(req, apotheosis_engine.d20_resolver, apotheosis_engine.event_logger)
	else:
		overwrite_pillar(slot_id)


func _on_ending_button_pressed(kind: String) -> void:
	if apotheosis_engine == null or active_campaign == null:
		return
	var dc := apotheosis_engine.compute_naming_turn_dc(active_campaign)
	var mods: Array[Dictionary] = []
	if kind == "STANDARD":
		var cs := _build_crucible_combat_state()
		var watchers := cs.gaze_graph.get_watchers_of(cs.protagonist_id, cs.units)
		if not watchers.is_empty():
			mods.append(D20Resolver.make_modifier("LIVING_WITNESSES", watchers.size() * 2))
	elif kind == "TARE":
		mods.append(D20Resolver.make_modifier("WALKING_BLIND_SPOT", 2))

	_pending_roll_kind = kind
	var req := {
		"check_id": "NAMING_TURN_%s" % kind,
		"title": "NAMING TURN: %s" % ("THE NEW WITNESS" if kind == "STANDARD" else "FIFTH THRONE (TARE)"),
		"actor_id": active_campaign.lead_id,
		"trigger_category": D20Resolver.TRIGGER_NAMING_DISRUPTION,
		"target_dc": dc,
		"modifiers": mods,
	}
	_roll_tray.open_check(req, apotheosis_engine.d20_resolver, apotheosis_engine.event_logger)


func _on_roll_tray_resolved(roll_res: Dictionary) -> void:
	var kind := _pending_roll_kind
	var raw_roll := int(roll_res.get("raw_roll", 10))
	_pending_roll_kind = ""
	match kind:
		"PILLAR":
			var sid := _pending_pillar_slot
			_pending_pillar_slot = ""
			overwrite_pillar(sid, raw_roll)
		"STANDARD":
			trigger_standard_ascension(raw_roll)
		"TARE":
			trigger_fifth_throne(raw_roll)


func _handle_ending_attempt(res: Dictionary) -> void:
	last_ending_result = res
	if bool(res.get("ok", false)):
		_show_epilogue(res)
		ending_reached.emit(res)
	else:
		var reason := String(res.get("reason", "BLOCKED"))
		_feedback_lbl.text = "Assize blocked: %s" % reason.replace("_", " ")
		_refresh_view()


func _show_epilogue(res: Dictionary) -> void:
	var edata: Dictionary = res.get("ending_data", {})
	_ep_title_lbl.text = String(edata.get("title", String(res.get("ending_id", "ENDING")))).to_upper()
	_ep_sub_lbl.text = String(edata.get("subtitle", ""))
	_ep_body_lbl.text = String(edata.get("epilogue", ""))

	var lead_name := active_campaign.lead_id if active_campaign != null else "PROTAGONIST"
	var av_cnt := active_campaign.defeated_avatar_ids.size() if active_campaign != null else 0
	var wt := active_campaign.get_anchor_weight() if active_campaign != null else 0
	var sh := active_campaign.shattered_anchor_ids.size() if active_campaign != null else 0
	var slv := active_exp_state.salvage_count if active_exp_state != null else (active_campaign.salvage_count if active_campaign != null else 0)
	_ep_stats_lbl.text = "LEAD: %s  |  AVATARS TOPPLED: %d/4  |  WEIGHT: %d  |  SHATTERED: %d  |  SALVAGE: %d" % [
		lead_name,
		av_cnt,
		wt,
		sh,
		slv,
	]
	_ritual_view.visible = false
	_epilogue_view.visible = true


func _refresh_view() -> void:
	if active_campaign == null or apotheosis_engine == null:
		return
	var wt := active_campaign.get_anchor_weight()
	var req_wt := apotheosis_engine.get_required_anchor_weight()
	var sh := active_campaign.shattered_anchor_ids.size()
	var req_sh := int(apotheosis_engine.config.get("quiet_abort_shattered_anchors_required", 2))
	var dc := apotheosis_engine.compute_naming_turn_dc(active_campaign)
	var passes := active_codebook.get_unused_passphrase_count() if active_codebook != null else 0
	var fk: Dictionary = active_exp_state.floor_knowledge if active_exp_state != null else active_campaign.floor_knowledge
	var samples := int(fk.get("mimic_voice_samples", {}).get(active_campaign.lead_id, 0))

	_header_stats_lbl.text = "WEIGHT: %d/%d | SHATTER: %d/%d | DC %d" % [wt, req_wt, sh, req_sh, dc]
	_status_strip_lbl.text = "LEAD: %s | PASSES: %d | MIMIC SMP: %d | SURV AVATARS: %d" % [
		active_campaign.lead_id,
		passes,
		samples,
		active_campaign.get_surviving_avatar_count(),
	]
	_gaze_toggle_btn.text = "GAZE: WITNESSING" if allies_witnessing else "GAZE: TURNED AWAY"
	_burn_pass_btn.disabled = (passes <= 0)

	# Refresh 4 Altar Pillars
	for slot_id in CodebookLedger.TACTICAL_SLOTS:
		var cw: Dictionary = _pillar_cards[slot_id]
		var slot_data := active_codebook.get_slot(slot_id) if active_codebook != null else {}
		var word := String(slot_data.get("shout_text", slot_id))
		var ink := String(slot_data.get("shout_ink", CodebookLedger.INK_BLACK))
		var is_done := apotheosis_engine.overwritten_pillars.has(slot_id)
		(cw["word"] as Label).text = word
		var i_lbl: Label = cw["ink"]
		var btn: Button = cw["btn"]
		var card: Panel = cw["panel"]
		if is_done:
			i_lbl.text = "SEALED"
			i_lbl.add_theme_color_override("font_color", Color(0.98, 0.86, 0.44))
			btn.text = "[ SEALED ]"
			btn.disabled = true
			card.add_theme_stylebox_override("panel", _flat_box(Color(0.14, 0.13, 0.09, 1.0), Color(0.92, 0.78, 0.36, 1.0), 1))
		elif ink == CodebookLedger.INK_BURNED_EAR:
			i_lbl.text = "BURNED! d20"
			i_lbl.add_theme_color_override("font_color", Color(0.96, 0.36, 0.34))
			btn.text = "BYPASS d20"
			btn.disabled = false
			card.add_theme_stylebox_override("panel", _flat_box(Color(0.15, 0.08, 0.09, 1.0), Color(0.84, 0.28, 0.28, 1.0), 1))
		else:
			i_lbl.text = "CLEAN INK"
			i_lbl.add_theme_color_override("font_color", Color(0.64, 0.88, 0.66))
			btn.text = "OVERWRITE"
			btn.disabled = false
			card.add_theme_stylebox_override("panel", _flat_box(Color(0.11, 0.12, 0.15, 1.0), Color(0.36, 0.34, 0.30, 1.0), 1))

	var all_pillars := apotheosis_engine.are_all_pillars_overwritten()
	var has_wt := apotheosis_engine.has_required_weight(active_campaign)

	# Standard Ascension readiness
	var std_ready := has_wt and all_pillars and allies_witnessing
	_std_btn.disabled = not std_ready
	if std_ready:
		_std_req_lbl.text = "READY (DC %d)" % dc
		_std_req_lbl.add_theme_color_override("font_color", Color(0.68, 0.92, 0.68))
	elif not has_wt:
		_std_req_lbl.text = "NEED WEIGHT %d/%d" % [wt, req_wt]
		_std_req_lbl.add_theme_color_override("font_color", Color(0.84, 0.62, 0.42))
	elif not all_pillars:
		_std_req_lbl.text = "PILLARS %d/4" % apotheosis_engine.overwritten_pillars.size()
		_std_req_lbl.add_theme_color_override("font_color", Color(0.84, 0.72, 0.44))
	else:
		_std_req_lbl.text = "NEED WITNESS GAZE"
		_std_req_lbl.add_theme_color_override("font_color", Color(0.92, 0.56, 0.42))

	# Fifth Throne: The Tare (Joram)
	var lead_u: CombatUnit = active_campaign.party_units.get(active_campaign.lead_id, null)
	var has_tare := lead_u != null and lead_u.has_trait("FIFTH_THRONE_INVERSION")
	var tare_ready := has_tare and has_wt and all_pillars and passes == 0 and samples == 0 and (not allies_witnessing)
	_tare_btn.disabled = not tare_ready
	if not has_tare:
		_tare_req_lbl.text = "JORAM DREDGE ONLY"
		_tare_req_lbl.add_theme_color_override("font_color", Color(0.56, 0.56, 0.62))
	elif tare_ready:
		_tare_req_lbl.text = "READY (0 GAZE / DC %d)" % dc
		_tare_req_lbl.add_theme_color_override("font_color", Color(0.84, 0.68, 0.98))
	else:
		var missing: PackedStringArray = []
		if not has_wt:
			missing.append("WT")
		if not all_pillars:
			missing.append("PIL")
		if passes > 0:
			missing.append("0-PASS")
		if samples > 0:
			missing.append("0-SMP")
		if allies_witnessing:
			missing.append("0-GAZE")
		_tare_req_lbl.text = "NEED: %s" % ",".join(missing)
		_tare_req_lbl.add_theme_color_override("font_color", Color(0.86, 0.64, 0.52))

	# Quiet Abort
	var abort_ready := sh >= req_sh
	_abort_btn.disabled = not abort_ready
	if abort_ready:
		_abort_req_lbl.text = "READY (%d/%d SHATTERED)" % [sh, req_sh]
		_abort_req_lbl.add_theme_color_override("font_color", Color(0.68, 0.92, 0.68))
	else:
		_abort_req_lbl.text = "SHATTER ANCHORS %d/%d" % [sh, req_sh]
		_abort_req_lbl.add_theme_color_override("font_color", Color(0.84, 0.62, 0.42))


func _flat_box(bg: Color, border: Color, bw: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	return sb


func _btn_box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.content_margin_left = 3.0
	sb.content_margin_right = 3.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	return sb


func _make_label(
	pos: Vector2,
	sz: Vector2,
	txt: String,
	font_sz: int,
	col: Color,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
) -> Label:
	var lbl := Label.new()
	lbl.theme = _dark_theme
	lbl.add_theme_font_size_override("font_size", font_sz)
	lbl.add_theme_color_override("font_color", col)
	lbl.position = pos
	lbl.size = sz
	lbl.set_deferred("size", sz)
	lbl.horizontal_alignment = align
	lbl.text = txt
	return lbl


func _make_button(pos: Vector2, sz: Vector2, txt: String, font_sz: int) -> Button:
	var btn := Button.new()
	btn.theme = _dark_theme
	btn.clip_text = true
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.position = pos
	btn.size = sz
	btn.set_deferred("size", sz)
	btn.text = txt
	return btn
