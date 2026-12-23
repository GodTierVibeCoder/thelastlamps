class_name ApotheosisEngine
extends RefCounted
## Pure headless Glass Belfry Apotheosis Ritual endgame engine (Phase 6).
## Loaded strictly from /data/apotheosis_ritual.json via GameData.
## Enforces all three pillars from WORLD_BIBLE.md Section 7:
##   1. Weight: >=2 Ritual Anchors (Joram starts with 1 natural Anchor Weight).
##   2. Liturgy: Overwrite all 4 Altar Pillars (HOLD, BREAK, SHIFT, TOOL); burned slots require d20 bypass.
##   3. Naming Turn (DC 18 + 2 per surviving Avatar):
##        - STANDARD_ASCENSION: Break OpSec in Witness Beam with allies locking Gaze on Protagonist.
##        - FIFTH_THRONE_THE_TARE (Joram): 0 Passphrases, 0 Mimic samples, ALL allies drop Gaze (0 Gaze on Joram).
##        - QUIET_ABORT: >=2 shattered outer Anchors unlocks shattering The Unblinking Shutter instead.

const ENDING_STANDARD := "STANDARD_ASCENSION"
const ENDING_FIFTH_THRONE := "FIFTH_THRONE_THE_TARE"
const ENDING_QUIET_ABORT := "QUIET_ABORT"

var game_data: GameData
var config: Dictionary = {}
var d20_resolver: D20Resolver
var event_logger: EventLogger
var overwritten_pillars: Array[String] = []


func _init(
	data: GameData,
	resolver: D20Resolver = null,
	logger: EventLogger = null
) -> void:
	game_data = data
	config = game_data.get_apotheosis_config() if game_data != null else {}
	d20_resolver = resolver if resolver != null else D20Resolver.new(777)
	event_logger = logger if logger != null else EventLogger.new()


func reset_pillars() -> void:
	overwritten_pillars.clear()


func get_required_anchor_weight() -> int:
	return int(config.get("anchor_weight_required", 2))


func has_required_weight(campaign: CampaignState) -> bool:
	return campaign != null and campaign.get_anchor_weight() >= get_required_anchor_weight()


func compute_naming_turn_dc(campaign: CampaignState) -> int:
	var base_dc := int(config.get("naming_turn_base_dc", 18))
	var per_surviving := int(config.get("per_surviving_avatar_dc_penalty", 2))
	var surviving := campaign.get_surviving_avatar_count() if campaign != null else 0
	return base_dc + surviving * per_surviving


func are_all_pillars_overwritten() -> bool:
	var req_slots: Array = config.get("required_liturgy_slots", CodebookLedger.TACTICAL_SLOTS)
	for s in req_slots:
		if not overwritten_pillars.has(String(s)):
			return false
	return true


func overwrite_altar_pillar(
	slot_id: String,
	codebook: CodebookLedger,
	actor_id: String = "PROTAGONIST",
	forced_bypass_roll: int = -1
) -> Dictionary:
	if not CodebookLedger.TACTICAL_SLOTS.has(slot_id):
		return {"ok": false, "reason": "INVALID_PILLAR_SLOT"}
	if overwritten_pillars.has(slot_id):
		return {"ok": true, "slot_id": slot_id, "already_overwritten": true}

	var slot_data := codebook.get_slot(slot_id) if codebook != null else {}
	var ink := String(slot_data.get("shout_ink", CodebookLedger.INK_BLACK))
	if ink == CodebookLedger.INK_BURNED_EAR:
		# Burned slots are auto-countered until bypassed via d20 Risk Check.
		var bypass_dc := int(config.get("burned_pillar_bypass_dc", 14))
		var req := {
			"check_id": "BYPASS_BURNED_PILLAR_%s" % slot_id,
			"actor_id": actor_id,
			"trigger_category": D20Resolver.TRIGGER_COMBAT_IMPROVISATION,
			"target_dc": bypass_dc,
			"modifiers": [],
		}
		var d20_res := d20_resolver.resolve(req, forced_bypass_roll, event_logger)
		if not bool(d20_res.get("succeeded", false)):
			return {
				"ok": false,
				"slot_id": slot_id,
				"reason": "BURNED_SLOT_AUTO_COUNTERED",
				"d20_result": d20_res,
			}
		overwritten_pillars.append(slot_id)
		event_logger.record(EventLogger.EVT_APOTHEOSIS, actor_id, {"action": "PILLAR_BYPASSED", "slot_id": slot_id})
		return {
			"ok": true,
			"slot_id": slot_id,
			"bypassed_burned": true,
			"d20_result": d20_res,
			"pillars_done": overwritten_pillars.size(),
		}

	overwritten_pillars.append(slot_id)
	event_logger.record(EventLogger.EVT_APOTHEOSIS, actor_id, {"action": "PILLAR_OVERWRITTEN", "slot_id": slot_id})
	return {
		"ok": true,
		"slot_id": slot_id,
		"bypassed_burned": false,
		"pillars_done": overwritten_pillars.size(),
	}


func attempt_standard_ascension(
	campaign: CampaignState,
	combat_state: CombatState,
	in_witness_beam: bool = true,
	forced_roll: int = -1,
	bonus_modifiers: Array[Dictionary] = []
) -> Dictionary:
	if not has_required_weight(campaign):
		return {"ok": false, "reason": "INSUFFICIENT_ANCHOR_WEIGHT", "weight": campaign.get_anchor_weight()}
	if not are_all_pillars_overwritten():
		return {"ok": false, "reason": "ALTAR_PILLARS_INCOMPLETE", "overwritten": overwritten_pillars.duplicate()}
	if not in_witness_beam:
		return {"ok": false, "reason": "NOT_IN_WITNESS_BEAM"}

	# Standard Leads must have living companions locking Gaze ON Protagonist to witness the Naming Turn.
	var living_comps := combat_state.get_living_companions()
	var gaze_watchers := combat_state.gaze_graph.get_watchers_of(combat_state.protagonist_id, combat_state.units)
	for comp in living_comps:
		if not comp.is_blind and comp.base_gaze_locks > 0 and not gaze_watchers.has(comp.unit_id):
			return {
				"ok": false,
				"reason": "MISSING_ALLY_WITNESS_GAZE",
				"unwitnessing_ally_id": comp.unit_id,
			}

	var dc := compute_naming_turn_dc(campaign)
	var mods: Array[Dictionary] = []
	for m in bonus_modifiers:
		mods.append(m.duplicate(true))
	if not gaze_watchers.is_empty():
		mods.append(D20Resolver.make_modifier("LIVING_WITNESSES", gaze_watchers.size() * 2))

	var req := {
		"check_id": "NAMING_TURN_STANDARD",
		"actor_id": campaign.lead_id,
		"trigger_category": D20Resolver.TRIGGER_NAMING_DISRUPTION,
		"target_dc": dc,
		"modifiers": mods,
	}
	var d20_res := d20_resolver.resolve(req, forced_roll, event_logger)
	var succeeded := bool(d20_res.get("succeeded", false))
	var ending_block: Dictionary = config.get("endings", {}).get(ENDING_STANDARD, {})
	var out := {
		"ok": succeeded,
		"ending_id": ENDING_STANDARD if succeeded else "",
		"ending_data": ending_block if succeeded else {},
		"target_dc": dc,
		"d20_result": d20_res,
		"reason": "" if succeeded else "NAMING_TURN_FAILED",
	}
	event_logger.record(EventLogger.EVT_APOTHEOSIS, campaign.lead_id, out)
	return out


func attempt_fifth_throne_the_tare(
	campaign: CampaignState,
	combat_state: CombatState,
	forced_roll: int = -1,
	bonus_modifiers: Array[Dictionary] = []
) -> Dictionary:
	var lead_unit: CombatUnit = campaign.party_units.get(campaign.lead_id, null)
	if lead_unit == null or not lead_unit.has_trait("FIFTH_THRONE_INVERSION"):
		return {"ok": false, "reason": "REQUIRES_FIFTH_THRONE_TRAIT"}
	if not has_required_weight(campaign):
		return {"ok": false, "reason": "INSUFFICIENT_ANCHOR_WEIGHT", "weight": campaign.get_anchor_weight()}
	if not are_all_pillars_overwritten():
		return {"ok": false, "reason": "ALTAR_PILLARS_INCOMPLETE", "overwritten": overwritten_pillars.duplicate()}

	# Joram's Inversion: 0 unused Passphrases, 0 Mimic voice samples, and ALL allies turn backs (0 Gaze on Joram).
	if combat_state.codebook.get_unused_passphrase_count() > 0:
		return {
			"ok": false,
			"reason": "PASSPHRASES_NOT_BURNED",
			"remaining": combat_state.codebook.get_unused_passphrase_count(),
		}
	if combat_state.get_mimic_voice_samples(combat_state.protagonist_id) > 0:
		return {
			"ok": false,
			"reason": "MIMIC_SAMPLES_NOT_CLEARED",
			"samples": combat_state.get_mimic_voice_samples(combat_state.protagonist_id),
		}
	var watchers := combat_state.gaze_graph.get_watchers_of(combat_state.protagonist_id, combat_state.units)
	if not watchers.is_empty():
		return {
			"ok": false,
			"reason": "MUST_BE_COMPLETELY_UNWITNESSED",
			"watchers": watchers,
		}

	var dc := compute_naming_turn_dc(campaign)
	var mods: Array[Dictionary] = []
	for m in bonus_modifiers:
		mods.append(m.duplicate(true))
	mods.append(D20Resolver.make_modifier("WALKING_BLIND_SPOT", 2))

	var req := {
		"check_id": "NAMING_TURN_THE_TARE",
		"actor_id": campaign.lead_id,
		"trigger_category": D20Resolver.TRIGGER_NAMING_DISRUPTION,
		"target_dc": dc,
		"modifiers": mods,
	}
	var d20_res := d20_resolver.resolve(req, forced_roll, event_logger)
	var succeeded := bool(d20_res.get("succeeded", false))
	var ending_block: Dictionary = config.get("endings", {}).get(ENDING_FIFTH_THRONE, {})
	var out := {
		"ok": succeeded,
		"ending_id": ENDING_FIFTH_THRONE if succeeded else "",
		"ending_data": ending_block if succeeded else {},
		"target_dc": dc,
		"d20_result": d20_res,
		"reason": "" if succeeded else "TARE_HIJACK_FAILED",
	}
	event_logger.record(EventLogger.EVT_APOTHEOSIS, campaign.lead_id, out)
	return out


func attempt_quiet_abort(campaign: CampaignState) -> Dictionary:
	var req_shattered := int(config.get("quiet_abort_shattered_anchors_required", 2))
	if campaign == null or campaign.shattered_anchor_ids.size() < req_shattered:
		return {
			"ok": false,
			"reason": "INSUFFICIENT_SHATTERED_ANCHORS",
			"shattered_count": campaign.shattered_anchor_ids.size() if campaign != null else 0,
			"required": req_shattered,
		}
	var ending_block: Dictionary = config.get("endings", {}).get(ENDING_QUIET_ABORT, {})
	var out := {
		"ok": true,
		"ending_id": ENDING_QUIET_ABORT,
		"ending_data": ending_block,
		"shattered_anchors": campaign.shattered_anchor_ids.duplicate(),
	}
	event_logger.record(EventLogger.EVT_APOTHEOSIS, campaign.lead_id, out)
	return out
