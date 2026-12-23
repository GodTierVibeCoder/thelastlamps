class_name NpcEncounterOverlay
extends Control
## Phase 6 480x270 Plain-Text Branching NPC OpSec Dialogue Overlay.
## Loaded from /data/npc_encounters.json via NpcOpsecEngine.
## Clearly tags OPSEC_CLEAN, D20_GAMBLE (wired to RollTrayOverlay), LOOSE_LIPS (intel leak warning),
## and RECRUIT choices without scrollbars or Sanity/Nerve/Doubt progress bars.

signal encounter_resolved(result: Dictionary)
signal overlay_closed()

const VIEWPORT_SIZE := Vector2(480.0, 270.0)
const MODAL_RECT := Rect2(20.0, 18.0, 440.0, 234.0)

var opsec_engine: NpcOpsecEngine
var active_campaign: CampaignState
var active_encounter_id: String = ""
var last_result: Dictionary = {}

var _dark_theme: Theme
var _scrim: ColorRect
var _modal: Panel
var _npc_name_lbl: Label
var _npc_role_lbl: Label
var _prompt_lbl: Label
var _choice_btns: Array[Button] = []
var _outcome_panel: Panel
var _outcome_lbl: Label
var _tags_lbl: Label
var _close_btn: Button
var _roll_tray: RollTrayOverlay

var _pending_d20_choice_id: String = ""


func _ready() -> void:
	custom_minimum_size = VIEWPORT_SIZE
	size = VIEWPORT_SIZE
	_dark_theme = Theme.new()
	_dark_theme.default_font_size = 8
	_build_ui()
	visible = false


func _build_ui() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(0.02, 0.03, 0.05, 0.80)
	_scrim.size = VIEWPORT_SIZE
	add_child(_scrim)

	_modal = Panel.new()
	_modal.position = MODAL_RECT.position
	_modal.size = MODAL_RECT.size
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.09, 0.10, 0.13, 1.0)
	st.border_color = Color(0.68, 0.56, 0.32, 1.0)
	st.set_border_width_all(2)
	_modal.add_theme_stylebox_override("panel", st)
	add_child(_modal)

	_npc_name_lbl = _make_label(Vector2(10.0, 6.0), Vector2(260.0, 14.0), "NPC ENCOUNTER", 9, Color(0.98, 0.86, 0.48, 1.0))
	_modal.add_child(_npc_name_lbl)

	_npc_role_lbl = _make_label(Vector2(260.0, 7.0), Vector2(170.0, 12.0), "", 7, Color(0.74, 0.80, 0.88, 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
	_modal.add_child(_npc_role_lbl)

	var div := ColorRect.new()
	div.color = Color(0.36, 0.30, 0.22, 0.9)
	div.position = Vector2(10.0, 22.0)
	div.size = Vector2(420.0, 1.0)
	_modal.add_child(div)

	_prompt_lbl = _make_label(Vector2(10.0, 27.0), Vector2(420.0, 44.0), "", 8, Color(0.90, 0.90, 0.94, 1.0))
	_prompt_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modal.add_child(_prompt_lbl)

	for i in range(3):
		var btn := _make_button(Vector2(10.0, 76.0 + float(i) * 26.0), Vector2(420.0, 22.0), "", 7)
		var idx := i
		btn.pressed.connect(func() -> void: _on_choice_button_pressed(idx))
		_modal.add_child(btn)
		_choice_btns.append(btn)

	_outcome_panel = Panel.new()
	_outcome_panel.position = Vector2(10.0, 156.0)
	_outcome_panel.size = Vector2(420.0, 48.0)
	var ost := StyleBoxFlat.new()
	ost.bg_color = Color(0.06, 0.07, 0.10, 1.0)
	ost.border_color = Color(0.32, 0.34, 0.40, 1.0)
	ost.set_border_width_all(1)
	_outcome_panel.add_theme_stylebox_override("panel", ost)
	_modal.add_child(_outcome_panel)

	_outcome_lbl = _make_label(Vector2(6.0, 4.0), Vector2(408.0, 28.0), "Choose your OpSec response above.", 7, Color(0.84, 0.88, 0.92, 1.0))
	_outcome_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_outcome_panel.add_child(_outcome_lbl)

	_tags_lbl = _make_label(Vector2(6.0, 34.0), Vector2(408.0, 11.0), "", 7, Color(0.98, 0.72, 0.38, 1.0))
	_outcome_panel.add_child(_tags_lbl)

	_close_btn = _make_button(Vector2(316.0, 208.0), Vector2(114.0, 20.0), "[ CLOSE / LEAVE ]", 7)
	_close_btn.pressed.connect(func() -> void: close_overlay())
	_modal.add_child(_close_btn)

	_roll_tray = RollTrayOverlay.new()
	_roll_tray.z_index = 20
	_roll_tray.check_resolved.connect(_on_roll_tray_resolved)
	add_child(_roll_tray)


func open_encounter(encounter_id: String, campaign: CampaignState, engine: NpcOpsecEngine = null) -> bool:
	DataLoader.ensure_loaded()
	active_campaign = campaign
	opsec_engine = engine if engine != null else NpcOpsecEngine.new(DataLoader.store, D20Resolver.new(606), EventLog.logger)
	var enc := opsec_engine.get_encounter(encounter_id)
	if enc.is_empty():
		return false

	active_encounter_id = encounter_id
	_pending_d20_choice_id = ""
	last_result = {}

	_npc_name_lbl.text = String(enc.get("display_name", encounter_id)).to_upper()
	_npc_role_lbl.text = String(enc.get("role", ""))
	_prompt_lbl.text = String(enc.get("opening_prompt", ""))
	_outcome_lbl.text = "Warning: Spoken names or camp plans enter Tampion's rumor graph."
	_tags_lbl.text = ""

	var choices: Array = enc.get("choices", [])
	for i in range(_choice_btns.size()):
		var btn := _choice_btns[i]
		if i < choices.size():
			var c: Dictionary = choices[i]
			var tone := String(c.get("tone", "OPSEC_CLEAN"))
			btn.visible = true
			btn.disabled = false
			btn.text = "[%s] %s" % [_tone_tag(tone), String(c.get("label", ""))]
			btn.set_meta("choice_id", String(c.get("choice_id", "")))
			btn.set_meta("has_d20", c.has("d20_check"))
		else:
			btn.visible = false

	visible = true
	return true


func close_overlay() -> void:
	visible = false
	overlay_closed.emit()


func choose_by_id(choice_id: String, forced_d20_roll: int = -1, selected_pushes: Array[String] = []) -> Dictionary:
	if opsec_engine == null or active_encounter_id.is_empty():
		return {"ok": false}
	var res := opsec_engine.resolve_choice(active_encounter_id, choice_id, active_campaign, forced_d20_roll, selected_pushes)
	_apply_resolution_display(res)
	return res


func _on_choice_button_pressed(idx: int) -> void:
	if idx < 0 or idx >= _choice_btns.size():
		return
	var btn := _choice_btns[idx]
	var cid := String(btn.get_meta("choice_id", ""))
	if cid.is_empty():
		return
	if bool(btn.get_meta("has_d20", false)):
		_pending_d20_choice_id = cid
		var req := opsec_engine.build_choice_d20_request(active_encounter_id, cid, active_campaign)
		_roll_tray.open_check(req, opsec_engine.d20_resolver, opsec_engine.event_logger)
	else:
		choose_by_id(cid)


func _on_roll_tray_resolved(roll_res: Dictionary) -> void:
	if _pending_d20_choice_id.is_empty():
		return
	var cid := _pending_d20_choice_id
	_pending_d20_choice_id = ""
	var raw_roll := int(roll_res.get("raw_roll", 10))
	var pushes: Array[String] = []
	for pc in roll_res.get("push_costs", []):
		pushes.append(String(pc.get("source", "")))
	choose_by_id(cid, raw_roll, pushes)


func _apply_resolution_display(res: Dictionary) -> void:
	last_result = res
	if not bool(res.get("ok", false)):
		_outcome_lbl.text = "Cannot choose option: %s" % String(res.get("reason", "BLOCKED"))
		return
	_outcome_lbl.text = String(res.get("outcome_text", ""))
	var eff: Dictionary = res.get("applied_effects", {})
	var tags: Array[String] = []
	if not String(eff.get("revealed_mortal_name", "")).is_empty():
		tags.append("MORTAL NAME LEARNED: %s" % String(eff["revealed_mortal_name"]))
	if not String(eff.get("recruited_companion_id", "")).is_empty():
		tags.append("RECRUITED: %s" % String(eff["recruited_companion_id"]))
	if not eff.get("leaked_names", []).is_empty():
		tags.append("NAME LEAKED TO RUMOR GRAPH!")
	if not eff.get("sold_intel_flags", []).is_empty():
		tags.append("INTEL LEAKED: %s" % ", ".join(PackedStringArray(eff["sold_intel_flags"])))
	if int(eff.get("salvage_delta", 0)) != 0:
		tags.append("SALVAGE %+d" % int(eff["salvage_delta"]))
	_tags_lbl.text = " | ".join(PackedStringArray(tags)) if not tags.is_empty() else "OPSEC CLEAN — ZERO INTEL LEAKED"
	for b in _choice_btns:
		b.disabled = true
	encounter_resolved.emit(res)


func _tone_tag(tone: String) -> String:
	match tone:
		"OPSEC_CLEAN":
			return "CLEAN"
		"D20_GAMBLE":
			return "d20"
		"LOOSE_LIPS":
			return "LEAK!"
		"RECRUIT":
			return "JOIN"
		_:
			return "ACT"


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
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.position = pos
	btn.size = sz
	btn.set_deferred("size", sz)
	btn.text = txt
	return btn
