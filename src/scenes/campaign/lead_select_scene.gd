class_name LeadSelectScene
extends Control
## Phase 6 480x270 Tampion Title & 5-Playable-Lead Selection Screen.
## Renders all 5 canonical Playable Leads (Tessa, Milos, Clara, Bettina, Joram) using
## tampion_leads_sheet.png + .json, displays their Dry Sluices opening briefing, starting
## Dialect Deck, gear, and stress profile from /data/*.json, and launches directly into
## Dry Sluices Exploration, Vertical-Slice Combat, or Rival Avatar Boss Fights.
## Hard Rule: Zero ScrollContainers and zero numeric Sanity/Nerve/Doubt bars.

signal launch_exploration_requested(campaign: CampaignState)
signal launch_avatar_boss_requested(campaign: CampaignState, avatar_id: String)
signal launch_skirmish_requested(campaign: CampaignState)
signal continue_saved_run_requested(summary: Dictionary)

const VIEWPORT_SIZE := Vector2(480.0, 270.0)
const LEADS_SHEET_PATH := "res://assets/sprites/tampion_leads_sheet.json"
const LEAD_ORDER: Array[String] = ["TESSA", "MILOS", "CLARA", "BETTINA", "JORAM"]
const AVATAR_ORDER: Array[String] = ["THE_PARHELION", "THE_CAST_TONGUE", "THE_RED_INDENTURE", "THE_OVERGRAFT"]

var leads_sheet: AsepriteSheet
var leads_frames: SpriteFrames

var selected_lead_id: String = "TESSA"
var selected_avatar_idx: int = 0
var active_campaign: CampaignState
var save_path: String = SaveManager.DEFAULT_SAVE_PATH

var _dark_theme: Theme
var _lead_cards: Dictionary = {} # lead_id -> {panel, btn, sprite, name_lbl, throne_lbl}
var _motto_lbl: Label
var _brief_title_lbl: Label
var _brief_role_lbl: Label
var _brief_opening_lbl: Label
var _brief_deck_lbl: Label
var _brief_gear_lbl: Label
var _brief_stress_lbl: Label
var _brief_desc_lbl: Label

var _continue_btn: Button
var _enter_sluices_btn: Button
var _cycle_avatar_btn: Button
var _fight_avatar_btn: Button
var _skirmish_btn: Button
var _mounted_child_scene: Control = null


func _ready() -> void:
	custom_minimum_size = VIEWPORT_SIZE
	size = VIEWPORT_SIZE
	DataLoader.ensure_loaded()
	_build_theme()
	_load_lead_sprites()
	_build_layout()
	select_lead("TESSA")
	refresh_continue_button()


func _build_theme() -> void:
	_dark_theme = Theme.new()
	_dark_theme.default_font_size = 8


func _load_lead_sprites() -> void:
	leads_sheet = AsepriteSheet.new()
	if not leads_sheet.load_from_file(LEADS_SHEET_PATH):
		return
	var abs_png := ProjectSettings.globalize_path(leads_sheet.image_path)
	if not FileAccess.file_exists(abs_png):
		return
	var img := Image.load_from_file(abs_png)
	if img == null:
		return
	var tex := ImageTexture.create_from_image(img)
	leads_frames = AsepriteSpriteFrames.build(leads_sheet, tex, true)


func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.09, 1.0)
	bg.size = VIEWPORT_SIZE
	add_child(bg)

	# Atmospheric header banner
	var hdr := _make_panel(Vector2(10.0, 6.0), Vector2(460.0, 22.0), Color(0.09, 0.10, 0.14, 1.0), Color(0.58, 0.48, 0.28, 1.0))
	add_child(hdr)
	var title_lbl := _make_label(Vector2(8.0, 4.0), Vector2(240.0, 14.0), "THE LAST LAMPS // TAMPION", 9, Color(0.98, 0.86, 0.48, 1.0))
	hdr.add_child(title_lbl)
	_motto_lbl = _make_label(Vector2(226.0, 5.0), Vector2(226.0, 12.0), "SIGHT PINS THREATS | SOUND EXPOSES YOU", 7, Color(0.76, 0.82, 0.90, 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
	hdr.add_child(_motto_lbl)

	# 5 Playable Lead Portrait Cards (y = 32..106)
	var card_w := 88.0
	var card_gap := 5.0
	for i in range(LEAD_ORDER.size()):
		var lid := LEAD_ORDER[i]
		var prof := DataLoader.get_playable_lead(lid)
		var cx := 10.0 + float(i) * (card_w + card_gap)
		var card := _make_panel(Vector2(cx, 32.0), Vector2(card_w, 74.0), Color(0.10, 0.11, 0.15, 1.0), Color(0.36, 0.34, 0.30, 1.0))
		add_child(card)

		var sprite: AnimatedSprite2D = null
		if leads_frames != null:
			sprite = AnimatedSprite2D.new()
			sprite.sprite_frames = leads_frames
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sprite.position = Vector2(card_w * 0.5, 25.0)
			sprite.scale = Vector2(1.15, 1.15)
			sprite.play(lid.to_lower())
			card.add_child(sprite)

		var full_name := String(prof.get("display_name", lid))
		var first_name := full_name.split(" ")[0].to_upper()
		var name_lbl := _make_label(Vector2(2.0, 46.0), Vector2(card_w - 4.0, 11.0), first_name, 8, Color(0.96, 0.92, 0.80, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
		card.add_child(name_lbl)

		var throne := String(prof.get("aligned_throne", "")).replace("THE_", "")
		var throne_lbl := _make_label(Vector2(2.0, 58.0), Vector2(card_w - 4.0, 11.0), throne, 7, Color(0.68, 0.78, 0.88, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
		card.add_child(throne_lbl)

		var hit_btn := Button.new()
		hit_btn.flat = true
		hit_btn.position = Vector2.ZERO
		hit_btn.size = Vector2(card_w, 74.0)
		hit_btn.set_deferred("size", Vector2(card_w, 74.0))
		hit_btn.pressed.connect(func() -> void: select_lead(lid))
		card.add_child(hit_btn)

		_lead_cards[lid] = {
			"panel": card,
			"btn": hit_btn,
			"sprite": sprite,
			"name_lbl": name_lbl,
			"throne_lbl": throne_lbl,
		}

	# Selected Lead Briefing & Opening Card (y = 110..232)
	var brief := _make_panel(Vector2(10.0, 110.0), Vector2(460.0, 122.0), Color(0.09, 0.10, 0.13, 1.0), Color(0.56, 0.46, 0.28, 1.0))
	add_child(brief)

	_brief_title_lbl = _make_label(Vector2(8.0, 5.0), Vector2(260.0, 13.0), "", 9, Color(0.98, 0.86, 0.48, 1.0))
	brief.add_child(_brief_title_lbl)

	_brief_opening_lbl = _make_label(Vector2(258.0, 6.0), Vector2(194.0, 12.0), "", 7, Color(0.76, 0.88, 0.96, 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
	brief.add_child(_brief_opening_lbl)

	_brief_role_lbl = _make_label(Vector2(8.0, 20.0), Vector2(444.0, 12.0), "", 7, Color(0.78, 0.78, 0.82, 1.0))
	brief.add_child(_brief_role_lbl)

	var div := ColorRect.new()
	div.color = Color(0.32, 0.28, 0.22, 0.8)
	div.position = Vector2(8.0, 34.0)
	div.size = Vector2(444.0, 1.0)
	brief.add_child(div)

	_brief_deck_lbl = _make_label(Vector2(8.0, 39.0), Vector2(222.0, 13.0), "", 7, Color(0.94, 0.88, 0.68, 1.0))
	brief.add_child(_brief_deck_lbl)

	_brief_gear_lbl = _make_label(Vector2(232.0, 39.0), Vector2(220.0, 13.0), "", 7, Color(0.76, 0.92, 0.78, 1.0))
	brief.add_child(_brief_gear_lbl)

	_brief_stress_lbl = _make_label(Vector2(8.0, 54.0), Vector2(444.0, 13.0), "", 7, Color(0.96, 0.66, 0.56, 1.0))
	brief.add_child(_brief_stress_lbl)

	_brief_desc_lbl = _make_label(Vector2(8.0, 72.0), Vector2(444.0, 44.0), "", 8, Color(0.88, 0.88, 0.92, 1.0))
	_brief_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief.add_child(_brief_desc_lbl)

	# Bottom Launch Action Bar (y = 238..262, x = 10..470)
	_continue_btn = _make_button(Vector2(10.0, 238.0), Vector2(96.0, 24.0), "[ NO SAVE ]", 7)
	_continue_btn.disabled = true
	_continue_btn.pressed.connect(func() -> void: continue_saved_run())
	add_child(_continue_btn)

	_enter_sluices_btn = _make_button(Vector2(110.0, 238.0), Vector2(116.0, 24.0), "[ NEW RUN: SLUICES ]", 7)
	_enter_sluices_btn.pressed.connect(func() -> void: launch_dry_sluices())
	add_child(_enter_sluices_btn)

	_cycle_avatar_btn = _make_button(Vector2(230.0, 238.0), Vector2(96.0, 24.0), "BOSS: DRY-LID", 7)
	_cycle_avatar_btn.pressed.connect(func() -> void: cycle_selected_avatar())
	add_child(_cycle_avatar_btn)

	_fight_avatar_btn = _make_button(Vector2(330.0, 238.0), Vector2(72.0, 24.0), "[ AVATAR ]", 7)
	_fight_avatar_btn.pressed.connect(func() -> void: launch_avatar_boss())
	add_child(_fight_avatar_btn)

	_skirmish_btn = _make_button(Vector2(406.0, 238.0), Vector2(64.0, 24.0), "[ ARENA ]", 7)
	_skirmish_btn.pressed.connect(func() -> void: launch_skirmish())
	add_child(_skirmish_btn)


func refresh_continue_button(path_override: String = "") -> bool:
	var target := path_override if not path_override.is_empty() else save_path
	if _continue_btn == null:
		return false
	if SaveManager.has_save(target):
		var summ := SaveManager.get_save_summary(target)
		var lid := String(summ.get("lead_id", "RUN"))
		var rid := String(summ.get("room_id", "ZONE 0")).replace("ROOM_", "R")
		var slv := int(summ.get("salvage_count", 0))
		_continue_btn.disabled = false
		_continue_btn.text = "[ CONT: %s ]" % lid
		if _motto_lbl != null:
			_motto_lbl.text = "SAVED: %s @ %s (SLV:%d)" % [lid, rid.left(14), slv]
		return true
	_continue_btn.disabled = true
	_continue_btn.text = "[ NO SAVE ]"
	if _motto_lbl != null:
		_motto_lbl.text = "SIGHT PINS THREATS | SOUND EXPOSES YOU"
	return false


func select_lead(lead_id: String) -> void:
	if not LEAD_ORDER.has(lead_id):
		return
	selected_lead_id = lead_id
	active_campaign = CampaignState.new(DataLoader.store, EventLog.logger)
	active_campaign.start_new_run(selected_lead_id)

	var prof := DataLoader.get_playable_lead(lead_id)
	var opening := DataLoader.get_opening(lead_id)
	var deck_id := String(prof.get("starting_dialect_deck_id", ""))
	var deck_def := DataLoader.get_dialect_deck(deck_id)
	var partner_id := String(prof.get("tutorial_partner_id", ""))
	var partner_prof := DataLoader.get_playable_lead(partner_id)

	# Highlight selected lead card
	for lid in _lead_cards.keys():
		var card: Panel = _lead_cards[lid]["panel"]
		var is_sel: bool = (String(lid) == selected_lead_id)
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.16, 0.14, 0.12, 1.0) if is_sel else Color(0.09, 0.10, 0.14, 1.0)
		st.border_color = Color(0.96, 0.78, 0.34, 1.0) if is_sel else Color(0.32, 0.30, 0.28, 1.0)
		st.set_border_width_all(2 if is_sel else 1)
		card.add_theme_stylebox_override("panel", st)

	_brief_title_lbl.text = "%s — %s" % [
		String(prof.get("display_name", lead_id)).to_upper(),
		String(prof.get("aligned_throne", "")).replace("_", " "),
	]
	_brief_opening_lbl.text = "\"%s\" (%s)" % [
		String(opening.get("opening_title", "")),
		String(opening.get("spawn_label", "")),
	]
	_brief_role_lbl.text = "%s | Partner: %s | Passphrase Slips: %d" % [
		String(prof.get("role", "")),
		String(partner_prof.get("display_name", partner_id)),
		int(prof.get("starting_passphrase_slips", 3)),
	]
	_brief_deck_lbl.text = "DECK: %s" % String(deck_def.get("display_name", deck_id))

	var gear_names: Array[String] = []
	for iid in prof.get("starting_items", []):
		var idef := DataLoader.get_item(String(iid))
		gear_names.append(String(idef.get("display_name", String(iid))))
	_brief_gear_lbl.text = "GEAR: %s" % ", ".join(PackedStringArray(gear_names))

	var ai_codename := String(prof.get("silent_ai_profile", {}).get("codename", ""))
	var anchor_note := " | +1 ANCHOR WEIGHT" if int(prof.get("starting_anchor_weight", 0)) > 0 else ""
	_brief_stress_lbl.text = "STRESS: %s | SILENT AI: %s%s" % [
		String(prof.get("primary_nerve_state", "")),
		ai_codename,
		anchor_note,
	]
	_brief_desc_lbl.text = String(opening.get("briefing", ""))
	_refresh_avatar_button()


func cycle_selected_avatar() -> void:
	selected_avatar_idx = (selected_avatar_idx + 1) % AVATAR_ORDER.size()
	_refresh_avatar_button()


func get_selected_avatar_id() -> String:
	return AVATAR_ORDER[selected_avatar_idx]


func _refresh_avatar_button() -> void:
	var aid := get_selected_avatar_id()
	var av := DataLoader.get_rival_avatar(aid)
	_cycle_avatar_btn.text = "BOSS: %s" % String(av.get("street_name", aid)).to_upper()


func launch_dry_sluices() -> ExplorationScene:
	if active_campaign == null:
		select_lead(selected_lead_id)
	launch_exploration_requested.emit(active_campaign)
	_clear_mounted_scene()
	var scene := ExplorationScene.new()
	add_child(scene)
	scene.save_path = save_path
	scene.setup_campaign_session(active_campaign)
	scene.return_to_title_requested.connect(_on_child_return_to_title)
	_mounted_child_scene = scene
	return scene


func continue_saved_run(path_override: String = "") -> ExplorationScene:
	var target := path_override if not path_override.is_empty() else save_path
	var loaded := SaveManager.load_from_file(target, DataLoader.store, null, EventLog.logger)
	if not bool(loaded.get("ok", false)):
		refresh_continue_button(target)
		return null
	active_campaign = loaded["campaign"]
	continue_saved_run_requested.emit(loaded.get("summary", {}))
	_clear_mounted_scene()
	var scene := ExplorationScene.new()
	add_child(scene)
	scene.setup_loaded_run(loaded, target)
	scene.return_to_title_requested.connect(_on_child_return_to_title)
	_mounted_child_scene = scene
	return scene


func _on_child_return_to_title() -> void:
	_clear_mounted_scene()
	refresh_continue_button()


func launch_avatar_boss(avatar_id_override: String = "") -> CombatScene:
	if active_campaign == null:
		select_lead(selected_lead_id)
	var aid := avatar_id_override if not avatar_id_override.is_empty() else get_selected_avatar_id()
	# Ensure 3rd companion joins for full 3-unit boss encounter demo
	if active_campaign.party_order.size() < 3:
		for candidate in LEAD_ORDER:
			if not active_campaign.party_units.has(candidate):
				active_campaign.recruit_companion(candidate)
				break
	active_campaign.learn_mortal_name(aid)
	launch_avatar_boss_requested.emit(active_campaign, aid)
	_clear_mounted_scene()
	var scene := CombatScene.new()
	add_child(scene)
	scene.setup_avatar_boss_encounter(aid, active_campaign)
	_mounted_child_scene = scene
	return scene


func launch_skirmish() -> CombatScene:
	if active_campaign == null:
		select_lead(selected_lead_id)
	launch_skirmish_requested.emit(active_campaign)
	_clear_mounted_scene()
	var scene := CombatScene.new()
	add_child(scene)
	scene.setup_vertical_slice_encounter({"deck_id": active_campaign.codebook.active_dialect_deck_id, "demo_fog_tool_for_comp_b": true})
	_mounted_child_scene = scene
	return scene


func _clear_mounted_scene() -> void:
	if _mounted_child_scene != null and is_instance_valid(_mounted_child_scene):
		_mounted_child_scene.queue_free()
		_mounted_child_scene = null


func _make_panel(pos: Vector2, sz: Vector2, bg: Color, border: Color) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = sz
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(1)
	p.add_theme_stylebox_override("panel", st)
	return p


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
