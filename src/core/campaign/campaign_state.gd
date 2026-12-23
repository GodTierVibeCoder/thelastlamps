class_name CampaignState
extends RefCounted
## Pure headless Tampion run state uniting Playable Lead openings, squad roster,
## Dialect Decks, known Avatar Mortal True Names, Ritual Anchors, NPC leaks,
## Speculator Shop escalation, and Blackout Camp continuity.

const ALL_AVATAR_IDS: Array[String] = [
	"THE_PARHELION",
	"THE_CAST_TONGUE",
	"THE_RED_INDENTURE",
	"THE_OVERGRAFT",
]

var game_data: GameData
var event_logger: EventLogger
var shop: SpeculatorShop
var codebook: CodebookLedger
var psychology: PsychologyEngine

var lead_id: String = "TESSA"
var current_district_id: String = "ZONE_0_DRY_SLUICES"
var visited_district_ids: Array[String] = ["ZONE_0_DRY_SLUICES"]
var opening_data: Dictionary = {}

var party_order: Array[String] = []
var party_units: Dictionary = {} # unit_id -> CombatUnit
var reserve_companion_ids: Array[String] = []
var recruited_side_companion_ids: Array[String] = []
var fallen_unrecruited_lead_ids: Array[String] = []
var completed_npc_encounter_ids: Array[String] = []

var salvage_count: int = 2
var room_exposure: int = 0
var inventory: Dictionary = {} # item_id -> int (-1 reusable)
var unlocked_deck_ids: Array[String] = []
var known_mortal_names: Array[String] = []

var defeated_avatar_ids: Array[String] = []
var claimed_anchor_ids: Array[String] = []
var shattered_anchor_ids: Array[String] = []
var natural_anchor_weight: int = 0

var floor_knowledge: Dictionary = {
	"burned_shouts": [] as Array[String],
	"clocked_shouts": [] as Array[String],
	"burned_signs": [] as Array[String],
	"mimic_voice_samples": {} as Dictionary,
	"leaked_names": [] as Array[String],
}
var sold_intel_flags: Array[String] = []


func _init(data: GameData, logger: EventLogger = null) -> void:
	game_data = data
	event_logger = logger if logger != null else EventLogger.new()
	shop = SpeculatorShop.new(game_data)
	psychology = PsychologyEngine.new()


func start_new_run(selected_lead_id: String, third_member_id: String = "") -> bool:
	var lead_prof := game_data.get_playable_lead(selected_lead_id)
	if lead_prof.is_empty():
		return false

	lead_id = selected_lead_id
	current_district_id = "ZONE_0_DRY_SLUICES"
	visited_district_ids = [current_district_id]
	opening_data = game_data.get_opening(lead_id)

	party_order.clear()
	party_units.clear()
	reserve_companion_ids.clear()
	recruited_side_companion_ids.clear()
	fallen_unrecruited_lead_ids.clear()
	completed_npc_encounter_ids.clear()
	inventory.clear()
	unlocked_deck_ids.clear()
	known_mortal_names.clear()
	defeated_avatar_ids.clear()
	claimed_anchor_ids.clear()
	shattered_anchor_ids.clear()
	sold_intel_flags.clear()
	salvage_count = 2
	room_exposure = 0

	floor_knowledge = {
		"burned_shouts": [] as Array[String],
		"clocked_shouts": [] as Array[String],
		"burned_signs": [] as Array[String],
		"mimic_voice_samples": {} as Dictionary,
		"leaked_names": [] as Array[String],
	}

	psychology = PsychologyEngine.new()
	shop = SpeculatorShop.new(game_data)

	natural_anchor_weight = int(lead_prof.get("starting_anchor_weight", 0))
	var start_deck_id := String(lead_prof.get("starting_dialect_deck_id", "BENCH_MARK_CANT"))
	var start_slips := int(lead_prof.get("starting_passphrase_slips", 3))
	codebook = CodebookLedger.new(game_data.get_dialect_deck(start_deck_id), lead_id, start_slips)
	unlocked_deck_ids.append(start_deck_id)

	var lead_unit := CombatUnit.create_party_member(lead_id, lead_prof, true, CombatUnit.LANE_FRONT)
	_register_party_unit(lead_unit)

	# Grant lead starting items
	for item_v in lead_prof.get("starting_items", []):
		_grant_profile_item(String(item_v))

	# Starting Mortal True Name knowledge (e.g., Clara knows Ottilie Raddle)
	if lead_unit.has_trait("KNOWN_TRUE_NAME_START"):
		var target_av := String(lead_prof.get("target_avatar_id", ""))
		if not target_av.is_empty() and target_av != "ANY":
			learn_mortal_name(target_av)

	# Add canonical tutorial partner from opening
	var partner_id := String(lead_prof.get("tutorial_partner_id", ""))
	if not partner_id.is_empty() and partner_id != lead_id:
		var p_prof := game_data.get_companion(partner_id)
		if not p_prof.is_empty():
			var p_unit := CombatUnit.create_party_member(partner_id, p_prof, false, CombatUnit.LANE_FRONT)
			_register_party_unit(p_unit)
			var p_deck := String(p_prof.get("starting_dialect_deck_id", ""))
			if not p_deck.is_empty() and not unlocked_deck_ids.has(p_deck):
				unlocked_deck_ids.append(p_deck)

	if not third_member_id.is_empty() and not party_units.has(third_member_id):
		var t_prof := game_data.get_companion(third_member_id)
		if not t_prof.is_empty():
			var t_unit := CombatUnit.create_party_member(third_member_id, t_prof, false, CombatUnit.LANE_REAR)
			_register_party_unit(t_unit)

	# Apply protagonist initial ally Doubt penalty (e.g. Joram's Void-Seam static)
	var doubt_pen := int(lead_prof.get("ally_initial_doubt_penalty_when_protagonist", 0))
	if doubt_pen > 0:
		var allies: Array[String] = []
		for uid in party_order:
			if uid != lead_id:
				allies.append(uid)
		psychology.apply_doubt_spike(allies, doubt_pen, "PROTAGONIST_INITIAL_DOUBT", event_logger)
		psychology.sync_all_to_units(party_units)

	event_logger.set_context(current_district_id, String(opening_data.get("spawn_room_id", "ROOM_01_NORTH_GATE")), 0)
	return true


func _register_party_unit(unit: CombatUnit) -> void:
	party_units[unit.unit_id] = unit
	if not party_order.has(unit.unit_id):
		party_order.append(unit.unit_id)
	psychology.register_unit(unit)


func _grant_profile_item(item_id: String) -> void:
	var item_def := game_data.get_item(item_id)
	var uses: Variant = item_def.get("uses", 1)
	if typeof(uses) == TYPE_STRING and String(uses) == "REUSABLE":
		add_item(item_id, -1)
	else:
		add_item(item_id, maxi(1, int(uses)))


func add_item(item_id: String, qty: int = 1) -> void:
	if qty < 0:
		inventory[item_id] = -1
		return
	if int(inventory.get(item_id, 0)) < 0:
		return
	inventory[item_id] = int(inventory.get(item_id, 0)) + qty


func has_item(item_id: String) -> bool:
	return int(inventory.get(item_id, 0)) != 0


func learn_mortal_name(avatar_id: String) -> void:
	if not avatar_id.is_empty() and not known_mortal_names.has(avatar_id):
		known_mortal_names.append(avatar_id)


func knows_mortal_name(avatar_id: String) -> bool:
	return known_mortal_names.has(avatar_id)


func leak_name(name_str: String) -> void:
	if name_str.is_empty():
		return
	var leaked: Array = floor_knowledge.get("leaked_names", [])
	if not leaked.has(name_str):
		leaked.append(name_str)
		floor_knowledge["leaked_names"] = leaked


func record_sold_intel(flag: String) -> void:
	if not flag.is_empty() and not sold_intel_flags.has(flag):
		sold_intel_flags.append(flag)


func recruit_companion(companion_id: String) -> Dictionary:
	var prof := game_data.get_companion(companion_id)
	if prof.is_empty():
		return {"ok": false, "reason": "UNKNOWN_COMPANION"}
	if party_units.has(companion_id) or reserve_companion_ids.has(companion_id):
		return {"ok": false, "reason": "ALREADY_RECRUITED"}

	var added_to_active := false
	if party_order.size() < 3:
		var lane := CombatUnit.LANE_REAR if party_order.size() >= 2 else CombatUnit.LANE_FRONT
		var u := CombatUnit.create_party_member(companion_id, prof, false, lane)
		_register_party_unit(u)
		added_to_active = true
	else:
		reserve_companion_ids.append(companion_id)

	if String(prof.get("companion_group", "")) == "SIDE_COMPANION":
		if not recruited_side_companion_ids.has(companion_id):
			recruited_side_companion_ids.append(companion_id)

	return {
		"ok": true,
		"companion_id": companion_id,
		"added_to_active_squad": added_to_active,
	}


func get_anchor_weight() -> int:
	return natural_anchor_weight + claimed_anchor_ids.size()


func get_surviving_avatar_count() -> int:
	var alive := 0
	for aid in ALL_AVATAR_IDS:
		if not defeated_avatar_ids.has(aid):
			alive += 1
	return alive


func on_avatar_defeated(avatar_id: String, shatter_anchor: bool = false) -> Dictionary:
	var av_prof := game_data.get_rival_avatar(avatar_id)
	if av_prof.is_empty():
		return {"ok": false, "reason": "UNKNOWN_AVATAR"}

	if not defeated_avatar_ids.has(avatar_id):
		defeated_avatar_ids.append(avatar_id)

	var anchor_id := String(av_prof.get("ritual_anchor_id", ""))
	if not anchor_id.is_empty():
		if shatter_anchor:
			if not shattered_anchor_ids.has(anchor_id):
				shattered_anchor_ids.append(anchor_id)
			claimed_anchor_ids.erase(anchor_id)
		else:
			if not claimed_anchor_ids.has(anchor_id):
				claimed_anchor_ids.append(anchor_id)
			shattered_anchor_ids.erase(anchor_id)

	# Special companion trophy drops (e.g. Ferdy's Stamped Brass Audit-Fork from Cast-Tongue)
	var special_drop_item := ""
	var drop_cfg: Dictionary = av_prof.get("special_drop_for_companion", {})
	if not drop_cfg.is_empty():
		var req_comp := String(drop_cfg.get("companion_id", ""))
		if party_units.has(req_comp) or reserve_companion_ids.has(req_comp):
			special_drop_item = String(drop_cfg.get("item_id", ""))
			if not special_drop_item.is_empty():
				add_item(special_drop_item, 1)

	var tier_res := shop.on_avatar_defeated()
	return {
		"ok": true,
		"avatar_id": avatar_id,
		"anchor_id": anchor_id,
		"shattered_anchor": shatter_anchor,
		"anchor_weight": get_anchor_weight(),
		"special_drop_item": special_drop_item,
		"shop_tier": int(tier_res.get("current_tier", shop.current_tier)),
	}


func record_fallen_unrecruited_lead(fallen_lead_id: String) -> Dictionary:
	if fallen_lead_id == lead_id or party_units.has(fallen_lead_id):
		return {"ok": false, "reason": "LEAD_IS_IN_ACTIVE_PARTY"}
	if not fallen_unrecruited_lead_ids.has(fallen_lead_id):
		fallen_unrecruited_lead_ids.append(fallen_lead_id)
	return shop.inject_fallen_lead_fallout(fallen_lead_id)


func travel_to_district(district_id: String) -> bool:
	var dist := game_data.get_district(district_id)
	if dist.is_empty():
		return false
	current_district_id = district_id
	if not visited_district_ids.has(district_id):
		visited_district_ids.append(district_id)
	return true


func build_exploration_state() -> ExplorationState:
	var exp_state := ExplorationState.new()
	exp_state.district_id = current_district_id
	exp_state.current_room_id = String(opening_data.get("spawn_room_id", "ROOM_01_NORTH_GATE"))
	exp_state.salvage_count = salvage_count
	exp_state.room_exposure = room_exposure
	exp_state.floor_knowledge = floor_knowledge.duplicate(true)
	if not exp_state.floor_knowledge.has("sold_intel_flags"):
		exp_state.floor_knowledge["sold_intel_flags"] = [] as Array[String]
	if not exp_state.floor_knowledge.has("rumor_graph"):
		exp_state.floor_knowledge["rumor_graph"] = [] as Array[Dictionary]
	for flag in sold_intel_flags:
		exp_state.record_rumor_intel(flag, "CAMPAIGN_SYNC")
	exp_state.unlocked_decks = unlocked_deck_ids.duplicate()
	exp_state.known_mortal_names = known_mortal_names.duplicate()
	for uid in party_order:
		exp_state.add_party_unit(party_units[uid])
	if not party_order.is_empty():
		exp_state.marching_watch[ExplorationState.WATCH_POINT] = party_order[0]
		exp_state.marching_watch[ExplorationState.WATCH_REARGUARD] = party_order[1] if party_order.size() > 1 else party_order[0]
		exp_state.marching_watch[ExplorationState.WATCH_LISTENER] = party_order[2] if party_order.size() > 2 else (party_order[1] if party_order.size() > 1 else party_order[0])
	for item_k in inventory.keys():
		exp_state.add_item(String(item_k), int(inventory[item_k]))
	exp_state.psychology = psychology
	return exp_state


func build_avatar_combat_state(avatar_id: String, include_add_enemies: Array[String] = []) -> CombatState:
	var cs := CombatState.new()
	var av_prof := game_data.get_rival_avatar(avatar_id)
	cs.district_id = String(av_prof.get("district_id", current_district_id))
	cs.room_id = "ARENA_%s" % avatar_id
	cs.room_exposure = room_exposure
	cs.floor_knowledge = floor_knowledge.duplicate(true)
	cs.codebook = codebook
	cs.psychology = psychology
	cs.known_mortal_names = known_mortal_names.duplicate()

	for item_k in inventory.keys():
		cs.add_combat_item(String(item_k), int(inventory[item_k]))

	for uid in party_order:
		cs.add_unit(party_units[uid])

	if not av_prof.is_empty():
		var boss_unit := CombatUnit.create_enemy(avatar_id, av_prof, CombatUnit.LANE_FRONT)
		cs.add_unit(boss_unit)

	for i in range(include_add_enemies.size()):
		var eid := include_add_enemies[i]
		var e_prof := game_data.get_enemy_archetype(eid)
		if not e_prof.is_empty():
			cs.add_unit(CombatUnit.create_enemy("%s_%d" % [eid, i + 1], e_prof, CombatUnit.LANE_MID))

	return cs
